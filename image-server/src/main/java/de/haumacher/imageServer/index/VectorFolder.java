/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer.index;

import java.io.IOException;
import java.nio.file.DirectoryStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.function.BiFunction;
import java.util.logging.Level;
import java.util.logging.Logger;
import org.apache.lucene.document.Document;
import org.apache.lucene.document.Field;
import org.apache.lucene.document.NumericDocValuesField;
import org.apache.lucene.document.StoredField;
import org.apache.lucene.document.StringField;
import org.apache.lucene.index.IndexWriter;
import org.apache.lucene.index.IndexWriterConfig;
import org.apache.lucene.index.LeafReaderContext;
import org.apache.lucene.index.MultiTerms;
import org.apache.lucene.index.NumericDocValues;
import org.apache.lucene.index.ReaderUtil;
import org.apache.lucene.index.StoredFields;
import org.apache.lucene.index.Term;
import org.apache.lucene.index.Terms;
import org.apache.lucene.index.TermsEnum;
import org.apache.lucene.search.DocIdSetIterator;
import org.apache.lucene.search.FieldExistsQuery;
import org.apache.lucene.search.IndexSearcher;
import org.apache.lucene.search.MatchAllDocsQuery;
import org.apache.lucene.search.PrefixQuery;
import org.apache.lucene.search.ScoreMode;
import org.apache.lucene.search.Scorer;
import org.apache.lucene.search.SearcherManager;
import org.apache.lucene.search.TermQuery;
import org.apache.lucene.search.TopDocs;
import org.apache.lucene.search.Weight;
import org.apache.lucene.store.ByteBuffersDirectory;
import org.apache.lucene.store.Directory;
import org.apache.lucene.store.FSDirectory;
import org.apache.lucene.store.LockObtainFailedException;
import org.apache.lucene.util.Bits;
import org.apache.lucene.util.BytesRef;

/**
 * A Lucene folder of vectors beside the H2 database of a {@link SpaceIndex}, filled album by album:
 * what the vectors of the content search ({@link VectorIndex}) and the vectors of the detected faces
 * ({@link FaceVectors}, issue #341) have in common.
 *
 * <h2>Album by album</h2>
 *
 * <p>
 * Every document of a vector carries the path of its album; per album one more document, its
 * <b>marker</b>, which holds no vector: the stamp of what the album was fed from, committed together
 * with its vectors, so that a process killed before a commit loses both and the album is fed again.
 * A tree that goes takes its vectors and markers along ({@link #removeTree(String)}).
 * </p>
 *
 * <h2>Stamped</h2>
 *
 * <p>
 * Every commit carries the layout of the documents ({@link #format()}), the generation of the H2
 * database the ids of the documents are of (another one empties the folder: its ids would name other
 * rows), and the stamp of the vectors it holds ({@link #stamp()}: the model that made them). A change
 * of the stamp drops every vector ({@link #reset}). Committed at most every {@link #COMMIT_MILLIS},
 * and when closed: a kill loses the last moments, and the markers say which albums they were.
 * </p>
 *
 * <h2>One per folder</h2>
 *
 * <p>
 * Opened once per folder and process and counted, like the text index: a test's second servlet over
 * the same space shares it. A folder Lucene cannot read is deleted and filled again; one held by
 * another process is kept in memory, as the H2 database is.
 * </p>
 */
public abstract class VectorFolder {

	private static final Logger LOG = Logger.getLogger(VectorFolder.class.getName());

	/** How long after a commit the next one waits at least. */
	static final long COMMIT_MILLIS = 2000;

	/** The Lucene RAM buffer when nobody set one, in bytes. */
	static final long DEFAULT_BUFFER = 4L * 1024 * 1024;

	/** The field a document of a vector is found by: the id of its row in H2. */
	protected static final String KEY = "key";

	/** The field of the path of the album of a document of a vector. */
	protected static final String ALBUM = "album";

	/** The field of the path of the album of a marker. */
	protected static final String MARKER = "marker";

	/** The doc value of the stamp of a marker. */
	protected static final String MARKER_STAMP = "stamp";

	/** The stored field of the path of a marker, see {@link #markers()}. */
	private static final String MARKER_PATH = "marker_path";

	private static final String FORMAT_KEY = "format";

	private static final String GENERATION_KEY = "generation";

	private static final String STAMP_KEY = "stamp";

	/** The open folders of this process. */
	private static final Map<Path, VectorFolder> OPEN = new HashMap<>();

	private final Path _folder;

	/** The space this folder belongs to, for the log. */
	protected final String _label;

	private Directory _directory;

	/** The writer, <code>null</code> where nothing could be opened. */
	protected IndexWriter _writer;

	private SearcherManager _searchers;

	private int _references;

	private boolean _persistent;

	private String _generation = "";

	private String _stamp = "";

	private boolean _dirty;

	private long _lastCommit;

	/** Counts every change of what this folder holds, see {@link #version()}. */
	private long _version;

	/** Creates a folder of vectors that is not opened yet, see {@link #acquire}. */
	protected VectorFolder(Path folder, String label) {
		_folder = folder;
		_label = label;
	}

	/** The layout of the documents this build writes; a folder of another one is emptied. */
	protected abstract int format();

	/** What this folder is called in the log, e.g. "vector index". */
	protected abstract String kind();

	/**
	 * The folder of vectors in the given folder, opened, created or rebuilt where needed; never
	 * fails, see {@link SpaceIndex}. One per folder and process, counted.
	 *
	 * @param folder
	 *        Where the index lives, <code>null</code> for one in memory.
	 * @param create
	 *        Creates the object of a folder not open yet.
	 */
	static <T extends VectorFolder> T acquire(Path folder, String label, BiFunction<Path, String, T> create,
			Class<T> type) {
		if (folder == null) {
			T result = create.apply(null, label);
			((VectorFolder) result).openInMemory();
			((VectorFolder) result)._references = 1;
			return result;
		}
		Path key = folder.toAbsolutePath().normalize();
		synchronized (OPEN) {
			VectorFolder open = OPEN.get(key);
			T result;
			if (open == null) {
				result = create.apply(key, label);
				VectorFolder created = result;
				created.open();
				if (created._persistent) {
					OPEN.put(key, created);
				}
			} else {
				result = type.cast(open);
			}
			((VectorFolder) result)._references++;
			return result;
		}
	}

	/** Whether this index is kept on disk. */
	public synchronized boolean isPersistent() {
		return _persistent;
	}

	/**
	 * Ties this index to the H2 database of the given generation; an index of another generation or
	 * {@link #format()} is emptied, see {@link VectorFolder}.
	 *
	 * @return Whether what it holds was kept.
	 */
	synchronized boolean attach(String generation) {
		if (_writer == null) {
			return false;
		}
		Map<String, String> data = commitData();
		if (generation.equals(_generation)
			|| (generation.equals(data.get(GENERATION_KEY)) && String.valueOf(format()).equals(data.get(FORMAT_KEY)))) {
			_generation = generation;
			_stamp = data.getOrDefault(STAMP_KEY, _stamp);
			return true;
		}
		try {
			if (!data.isEmpty()) {
				LOG.info("The " + kind() + " of '" + _label + "' belongs to another index; it is filled again.");
			}
			_writer.deleteAll();
			_generation = generation;
			_stamp = "";
			_version++;
			commit();
			_searchers.maybeRefreshBlocking();
		} catch (IOException | RuntimeException ex) {
			LOG.log(Level.WARNING, "Cannot empty the " + kind() + " of '" + _label + "': " + ex.getMessage(), ex);
		}
		return false;
	}

	/**
	 * The stamp of the vectors this index holds, the empty string before any: what made them, see
	 * {@link VectorFolder}.
	 */
	public synchronized String stamp() {
		return _stamp;
	}

	/**
	 * Drops every vector, and holds those of the given stamp from now on: a new model is not
	 * comparable to the old one in a single number.
	 */
	public synchronized void reset(String stamp) {
		if (_writer == null) {
			return;
		}
		try {
			_writer.deleteAll();
			_stamp = stamp;
			_version++;
			commit();
			_searchers.maybeRefreshBlocking();
		} catch (IOException | RuntimeException ex) {
			LOG.log(Level.WARNING, "Cannot empty the " + kind() + " of '" + _label + "': " + ex.getMessage(), ex);
		}
	}

	/** Lets Lucene buffer the given number of bytes of new documents before it writes a segment. */
	synchronized void setBuffer(long bytes) {
		if (_writer != null) {
			_writer.getConfig().setRAMBufferSizeMB(Math.max(1.0, bytes / (1024.0 * 1024.0)));
		}
	}

	// --- The markers. ---

	/**
	 * The stamp the album at the given path was last fed with; <code>0</code> for an album never fed
	 * (or whose feed was not committed before a kill).
	 */
	public long marker(String path) {
		try {
			return search(searcher -> {
				TopDocs found = searcher.search(new TermQuery(new Term(MARKER, path)), 1);
				if (found.scoreDocs.length == 0) {
					return Long.valueOf(0);
				}
				int doc = found.scoreDocs[0].doc;
				List<LeafReaderContext> leaves = searcher.getIndexReader().leaves();
				LeafReaderContext leaf = leaves.get(ReaderUtil.subIndex(doc, leaves));
				NumericDocValues stamps = leaf.reader().getNumericDocValues(MARKER_STAMP);
				return Long.valueOf(stamps != null && stamps.advanceExact(doc - leaf.docBase) ? stamps.longValue() : 0);
			}).longValue();
		} catch (IOException ex) {
			LOG.log(Level.WARNING, "Cannot read the " + kind() + " of '" + _label + "': " + ex.getMessage(), ex);
			return 0;
		}
	}

	/**
	 * The stamp of every album this index holds a marker of, by its path: one pass over the markers,
	 * for a comparison of the whole index with H2.
	 */
	public Map<String, Long> markers() throws IOException {
		return search(searcher -> {
			Map<String, Long> result = new HashMap<>();
			Weight weight = searcher.createWeight(searcher.rewrite(new FieldExistsQuery(MARKER_STAMP)),
				ScoreMode.COMPLETE_NO_SCORES, 1f);
			for (LeafReaderContext leaf : searcher.getIndexReader().leaves()) {
				Scorer scorer = weight.scorer(leaf);
				if (scorer == null) {
					continue;
				}
				Bits live = leaf.reader().getLiveDocs();
				NumericDocValues stamps = leaf.reader().getNumericDocValues(MARKER_STAMP);
				StoredFields stored = leaf.reader().storedFields();
				DocIdSetIterator docs = scorer.iterator();
				for (int doc = docs.nextDoc(); doc != DocIdSetIterator.NO_MORE_DOCS; doc = docs.nextDoc()) {
					if ((live != null && !live.get(doc)) || stamps == null || !stamps.advanceExact(doc)) {
						continue;
					}
					String path = stored.document(doc).get(MARKER_PATH);
					if (path != null) {
						result.put(path, Long.valueOf(stamps.longValue()));
					}
				}
			}
			return result;
		});
	}

	/** Sets the marker of the album at the given path; part of a feed, see {@link VectorFolder}. */
	protected void putMarker(String path, long stamp) throws IOException {
		Document marker = new Document();
		marker.add(new StringField(MARKER, path, Field.Store.NO));
		marker.add(new StoredField(MARKER_PATH, path));
		marker.add(new NumericDocValuesField(MARKER_STAMP, stamp));
		_writer.updateDocument(new Term(MARKER, path), marker);
	}

	/** Forgets the album at the given path and every album below it, its vectors and its marker. */
	public synchronized void removeTree(String path) {
		if (_writer == null) {
			return;
		}
		try {
			if (path.isEmpty()) {
				_writer.deleteDocuments(new MatchAllDocsQuery());
			} else {
				_writer.deleteDocuments(new Term(ALBUM, path), new Term(MARKER, path));
				_writer.deleteDocuments(new PrefixQuery(new Term(ALBUM, path + "/")),
					new PrefixQuery(new Term(MARKER, path + "/")));
			}
			changed();
		} catch (IOException | RuntimeException ex) {
			LOG.log(Level.WARNING, "Cannot write the " + kind() + " of '" + _label + "': " + ex.getMessage(), ex);
		}
	}

	/** Forgets the album at the given path alone, its vectors and its marker; the albums below it stay. */
	public synchronized void removeAlbum(String path) {
		if (_writer == null) {
			return;
		}
		try {
			_writer.deleteDocuments(new Term(ALBUM, path), new Term(MARKER, path));
			changed();
		} catch (IOException | RuntimeException ex) {
			LOG.log(Level.WARNING, "Cannot write the " + kind() + " of '" + _label + "': " + ex.getMessage(), ex);
		}
	}

	/** The paths of every album this index holds a marker of, sorted. */
	public List<String> albums() throws IOException {
		return albums("");
	}

	/** The paths of the albums at or below the given path this index holds a marker of, sorted. */
	public List<String> albums(String path) throws IOException {
		String below = path + "/";
		BytesRef end = new BytesRef(below);
		return search(searcher -> {
			List<String> result = new ArrayList<>();
			Terms terms = MultiTerms.getTerms(searcher.getIndexReader(), MARKER);
			if (terms == null) {
				return result;
			}
			TermsEnum each = terms.iterator();
			if (each.seekCeil(new BytesRef(path)) == TermsEnum.SeekStatus.END) {
				return result;
			}
			for (BytesRef term = each.term(); term != null; term = each.next()) {
				String known = term.utf8ToString();
				if (!path.isEmpty() && !known.equals(path) && !known.startsWith(below)) {
					if (term.compareTo(end) > 0) {
						// Past everything below: "a b" sorts between "a" and "a/".
						break;
					}
					continue;
				}
				// A term outlives its documents until a merge: only a marker still there counts.
				if (searcher.count(new TermQuery(new Term(MARKER, BytesRef.deepCopyOf(term)))) > 0) {
					result.add(known);
				}
			}
			return result;
		});
	}

	/**
	 * Makes what was written searchable, and commits it where the last commit is long enough ago;
	 * the end of every write.
	 */
	protected void changed() throws IOException {
		_dirty = true;
		_version++;
		_searchers.maybeRefreshBlocking();
		if (commitsOnWrite() && System.currentTimeMillis() - _lastCommit >= COMMIT_MILLIS) {
			commit();
		}
	}

	/**
	 * Whether a write commits where the last commit is long enough ago; <code>false</code> for a
	 * folder whose owner commits by {@link #flush()} on a thread of its own, so that a request never
	 * waits for the disk.
	 */
	protected boolean commitsOnWrite() {
		return true;
	}

	/**
	 * The format the vectors of this folder are written in, <code>null</code> for Lucene's default
	 * (an HNSW graph beside the vectors). Read back by its name, so only a format Lucene knows by
	 * itself may be given here, see <code>faq/search-index.md</code>.
	 */
	protected org.apache.lucene.codecs.KnnVectorsFormat vectorsFormat() {
		return null;
	}

	/** Commits what was written, if anything; what a test does before it kills a process. */
	public synchronized void flush() {
		if (_writer == null || !_dirty) {
			return;
		}
		try {
			commit();
		} catch (IOException | RuntimeException ex) {
			LOG.log(Level.WARNING, "Cannot commit the " + kind() + " of '" + _label + "': " + ex.getMessage(), ex);
		}
	}

	/**
	 * A number that changes whenever what this index holds changes: the key of what is derived from
	 * all of it. Only ever compared for equality, and only within this process.
	 */
	public synchronized long version() {
		return _version;
	}

	/** A copy of the given vector of length 1, <code>null</code> for a vector of none. */
	static float[] normalized(float[] vector) {
		double sum = 0;
		for (float value : vector) {
			sum += value * value;
		}
		if (!(sum > 0) || Double.isInfinite(sum)) {
			return null;
		}
		double length = Math.sqrt(sum);
		float[] result = new float[vector.length];
		for (int n = 0; n < vector.length; n++) {
			result[n] = (float) (vector[n] / length);
		}
		return result;
	}

	/** Reads the index. */
	protected interface Read<T> {

		/** Reads through the given searcher. */
		T run(IndexSearcher searcher) throws IOException;
	}

	/** Runs the given read on a searcher of what was written last. */
	protected <T> T search(Read<T> read) throws IOException {
		SearcherManager searchers;
		synchronized (this) {
			searchers = _searchers;
		}
		if (searchers == null) {
			throw new IOException("The " + kind() + " of '" + _label + "' is not open.");
		}
		IndexSearcher searcher = searchers.acquire();
		try {
			return read.run(searcher);
		} finally {
			searchers.release(searcher);
		}
	}

	/** Gives back one reference; the last closes the index, committing what was written. */
	void release() {
		if (_folder != null) {
			synchronized (OPEN) {
				if (--_references > 0) {
					return;
				}
				OPEN.remove(_folder);
			}
		}
		synchronized (this) {
			flush();
			disconnect();
		}
	}

	// --- Opening. ---

	private void open() {
		try {
			connect(FSDirectory.open(_folder));
			_persistent = true;
			return;
		} catch (LockObtainFailedException ex) {
			LOG.warning("The " + kind() + " of '" + _label + "' is used by another process (" + ex.getMessage()
				+ "); this server keeps its own in memory.");
			disconnect();
			openInMemory();
			return;
		} catch (IOException | RuntimeException ex) {
			LOG.log(Level.WARNING, "The " + kind() + " of '" + _label + "' cannot be opened (" + ex.getMessage()
				+ "); it is deleted and filled again.", ex);
			disconnect();
		}
		try {
			deleteFiles();
			connect(FSDirectory.open(_folder));
			_persistent = true;
		} catch (IOException | RuntimeException ex) {
			LOG.log(Level.WARNING, "The " + kind() + " of '" + _label + "' cannot be created (" + ex.getMessage()
				+ "); this server keeps it in memory.", ex);
			disconnect();
			openInMemory();
		}
	}

	private void openInMemory() {
		try {
			connect(new ByteBuffersDirectory());
			_persistent = false;
		} catch (IOException | RuntimeException ex) {
			LOG.log(Level.SEVERE, "The " + kind() + " of '" + _label + "' cannot be opened at all: " + ex.getMessage(), ex);
			disconnect();
		}
	}

	private void connect(Directory directory) throws IOException {
		_directory = directory;
		IndexWriterConfig config = new IndexWriterConfig();
		config.setOpenMode(IndexWriterConfig.OpenMode.CREATE_OR_APPEND);
		config.setRAMBufferSizeMB(DEFAULT_BUFFER / (1024.0 * 1024.0));
		config.setCommitOnClose(false);
		org.apache.lucene.codecs.KnnVectorsFormat format = vectorsFormat();
		if (format != null) {
			// The default codec, under its own name, with the given format for every vector field:
			// what is read back goes by the names of the codec and the format, both Lucene's own.
			org.apache.lucene.codecs.Codec codec = org.apache.lucene.codecs.Codec.getDefault();
			config.setCodec(new org.apache.lucene.codecs.FilterCodec(codec.getName(), codec) {
				private final org.apache.lucene.codecs.KnnVectorsFormat _vectors =
					new org.apache.lucene.codecs.perfield.PerFieldKnnVectorsFormat() {
						@Override
						public org.apache.lucene.codecs.KnnVectorsFormat getKnnVectorsFormatForField(String field) {
							return format;
						}
					};

				@Override
				public org.apache.lucene.codecs.KnnVectorsFormat knnVectorsFormat() {
					return _vectors;
				}
			});
		}
		_writer = new IndexWriter(directory, config);
		_searchers = new SearcherManager(_writer, null);
		_stamp = commitData().getOrDefault(STAMP_KEY, "");
		_lastCommit = System.currentTimeMillis();
	}

	private void disconnect() {
		if (_searchers != null) {
			try {
				_searchers.close();
			} catch (IOException ex) {
				LOG.log(Level.FINE, "Closing the searchers failed: " + ex.getMessage(), ex);
			}
			_searchers = null;
		}
		if (_writer != null) {
			try {
				_writer.close();
			} catch (IOException | RuntimeException ex) {
				LOG.log(Level.FINE, "Closing the writer of the " + kind() + " failed: " + ex.getMessage(), ex);
			}
			_writer = null;
		}
		if (_directory != null) {
			try {
				_directory.close();
			} catch (IOException ex) {
				LOG.log(Level.FINE, "Closing the folder of the " + kind() + " failed: " + ex.getMessage(), ex);
			}
			_directory = null;
		}
	}

	private void deleteFiles() throws IOException {
		if (!Files.isDirectory(_folder)) {
			return;
		}
		try (DirectoryStream<Path> files = Files.newDirectoryStream(_folder)) {
			for (Path file : files) {
				Files.deleteIfExists(file);
			}
		}
	}

	private Map<String, String> commitData() {
		Map<String, String> result = new HashMap<>();
		Iterable<Map.Entry<String, String>> data = _writer.getLiveCommitData();
		if (data != null) {
			for (Map.Entry<String, String> entry : data) {
				result.put(entry.getKey(), entry.getValue());
			}
		}
		return result;
	}

	private void commit() throws IOException {
		Map<String, String> data = new HashMap<>();
		data.put(FORMAT_KEY, String.valueOf(format()));
		data.put(GENERATION_KEY, _generation);
		data.put(STAMP_KEY, _stamp);
		_writer.setLiveCommitData(data.entrySet());
		_writer.commit();
		_dirty = false;
		_lastCommit = System.currentTimeMillis();
	}
}
