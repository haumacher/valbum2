/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer.index;

import java.io.IOException;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Collection;
import java.util.List;
import org.apache.lucene.document.Document;
import org.apache.lucene.document.Field;
import org.apache.lucene.document.KnnFloatVectorField;
import org.apache.lucene.document.NumericDocValuesField;
import org.apache.lucene.document.StringField;
import org.apache.lucene.index.FieldInfo;
import org.apache.lucene.index.FieldInfos;
import org.apache.lucene.index.LeafReaderContext;
import org.apache.lucene.index.NumericDocValues;
import org.apache.lucene.index.Term;
import org.apache.lucene.index.VectorSimilarityFunction;
import org.apache.lucene.search.DocIdSetIterator;
import org.apache.lucene.search.FieldExistsQuery;
import org.apache.lucene.search.FloatVectorSimilarityQuery;
import org.apache.lucene.search.Query;
import org.apache.lucene.search.ScoreMode;
import org.apache.lucene.search.Scorer;
import org.apache.lucene.search.Weight;
import org.apache.lucene.util.Bits;

/**
 * The vectors of every face detected in a space (issue #341), in a Lucene folder
 * <code>.valbum/index/{@value #DIRECTORY_NAME}/</code> beside the H2 database of the
 * {@link SpaceIndex}: what finds the faces a newly named face (or one whose name was taken back)
 * may change the recognition of, by comparing it to every face of the library, off the heap.
 *
 * <h2>Layout</h2>
 *
 * <p>
 * One document per detected face that has numbers, keyed by the id of its row in the table
 * <code>faces</code> of H2 (see <code>de.haumacher.imageServer.faces.FaceStore</code>), with
 * <code>{@value #VECTOR}</code> as a {@link KnnFloatVectorField} (dot product of the normalised
 * vector, which is its cosine), the id as a doc value (the answer) and the path of its album (for
 * an album fed again, and a tree that goes). Nothing of a decision is in here: whether a face is
 * confirmed, rejected or open is H2's business, so a decision never touches a vector; only a new
 * detection does. Per album one marker, see {@link VectorFolder}, whose stamp is the hash of the
 * album's rows H2 holds (<code>face_albums.faces</code>): a marker that differs from H2 after a kill
 * is fed again from H2, not from a sidecar.
 * </p>
 *
 * <h2>Flat, no graph</h2>
 *
 * <p>
 * The question asked here is never "the nearest ten" but "every face within this cosine", and it
 * is answered exactly: {@link #within(float[], float)} is Lucene's
 * {@link FloatVectorSimilarityQuery} with a decay of <code>1</code>, which compares every vector of
 * every segment (<code>AbstractVectorSimilarityQuery</code>, <code>DECAY_MAX_QUALITY</code>) and
 * collects a document whose score — <code>(1 + cos) / 2</code> for a dot product — reaches the given
 * one. So the vectors are written without an HNSW graph ({@link #vectorsFormat()}): the measurement
 * of issue #341 found the graph took 27 of the 36 seconds of filling 100 000 faces, while the walk of
 * it was no faster than comparing every vector (12–16 ms) and missed faces (9 of 42 of a rare
 * person). Compared with the alternatives: reading every vector from H2 costs some 300 ms, and an
 * array of all of them on the heap 51 MB per 100 000 faces; Lucene's files are memory-mapped, off
 * the heap, and the comparison runs over them in place.
 * </p>
 *
 * <p>
 * Stamped with the face model; an index of another one is emptied and filled again from H2. A
 * folder of its own and not documents of {@link VectorIndex}: the two are of different models and
 * change for different reasons. Committed by the store's own thread ({@link #flush()}), never on a
 * write, so that a request never waits for the disk. Opened only where the space looks for faces:
 * a space that does not has no such folder.
 * </p>
 */
public final class FaceVectors extends VectorFolder {

	/** The folder below the {@link SpaceIndex#getDirectory() index folder} the face vectors are kept in. */
	public static final String DIRECTORY_NAME = "faces";

	/** The field of the vector of a face. */
	public static final String VECTOR = "v_face";

	/** The layout of the documents this build writes; an index of another one is emptied. */
	public static final int FORMAT = 1;

	/** The doc value of the id of the row of a face. */
	private static final String ROW = "row";

	/** A face with its vector, as {@link #write} adds it. */
	public record Entry(long row, float[] vector) {
		// A pair.
	}

	private FaceVectors(Path folder, String label) {
		super(folder, label);
	}

	/**
	 * The face vectors in the given folder, opened, created or rebuilt where needed; never fails,
	 * see {@link SpaceIndex}.
	 *
	 * @param folder
	 *        Where the index lives, <code>null</code> for one in memory.
	 */
	static FaceVectors acquire(Path folder, String label) {
		return acquire(folder, label, FaceVectors::new, FaceVectors.class);
	}

	@Override
	protected int format() {
		return FORMAT;
	}

	@Override
	protected String kind() {
		return "face vector index";
	}

	/** The store commits on its own thread, see {@link FaceVectors}. */
	@Override
	protected boolean commitsOnWrite() {
		return false;
	}

	/**
	 * The vectors flat, without an HNSW graph, see {@link FaceVectors}: Lucene's own format under its
	 * own name (so it is read back without a format of ours registered anywhere), told to build a
	 * graph for no segment however large — its threshold of the expected visited nodes is never
	 * reached (<code>Lucene99HnswVectorsWriter#shouldCreateGraph</code>).
	 */
	@Override
	protected org.apache.lucene.codecs.KnnVectorsFormat vectorsFormat() {
		return new org.apache.lucene.codecs.lucene99.Lucene99HnswVectorsFormat(
			org.apache.lucene.codecs.lucene99.Lucene99HnswVectorsFormat.DEFAULT_MAX_CONN,
			org.apache.lucene.codecs.lucene99.Lucene99HnswVectorsFormat.DEFAULT_BEAM_WIDTH, Integer.MAX_VALUE);
	}

	/**
	 * Feeds the album at the given path: every face it held goes, the given ones come, and its
	 * marker is set to the given stamp, all in the same commit. Searchable when this returns.
	 *
	 * <p>
	 * A vector of another number of dimensions than the vectors already held is left out: Lucene
	 * keeps one number per field, and a face of another model is no face to compare with.
	 * </p>
	 */
	public synchronized void write(String path, long stamp, Collection<Entry> faces) throws IOException {
		if (_writer == null) {
			throw new IOException("The face vector index of '" + _label + "' is not open.");
		}
		_writer.deleteDocuments(new Term(ALBUM, path));
		for (Entry entry : faces) {
			float[] vector = entry.vector() == null ? null : normalized(entry.vector());
			if (vector == null) {
				// A vector of nothing points nowhere.
				continue;
			}
			String key = Long.toString(entry.row());
			Document document = new Document();
			document.add(new StringField(KEY, key, Field.Store.NO));
			document.add(new StringField(ALBUM, path, Field.Store.NO));
			document.add(new NumericDocValuesField(ROW, entry.row()));
			document.add(new KnnFloatVectorField(VECTOR, vector, VectorSimilarityFunction.DOT_PRODUCT));
			try {
				_writer.addDocument(document);
			} catch (IllegalArgumentException ex) {
				// Another number of dimensions than the field has.
				continue;
			}
		}
		putMarker(path, stamp);
		changed();
	}

	/**
	 * Sets the marker of the album at the given path and leaves its vectors as they are: what a
	 * decision changes, which touches no vector.
	 */
	public synchronized void mark(String path, long stamp) throws IOException {
		if (_writer == null) {
			throw new IOException("The face vector index of '" + _label + "' is not open.");
		}
		putMarker(path, stamp);
		changed();
	}

	/**
	 * The ids of the rows of every face whose vector has at least the given cosine to the given
	 * vector, every vector compared, see {@link FaceVectors}.
	 *
	 * @param target
	 *        The vector to look around, normalised here; one of another number of dimensions finds
	 *        nothing.
	 * @param cosine
	 *        The least cosine a face must have to the target to be found.
	 */
	public long[] within(float[] target, float cosine) throws IOException {
		float[] query = target == null ? null : normalized(target);
		if (query == null) {
			return new long[0];
		}
		return search(searcher -> {
			FieldInfo info = FieldInfos.getMergedFieldInfos(searcher.getIndexReader()).fieldInfo(VECTOR);
			if (info == null || info.getVectorDimension() != query.length) {
				return new long[0];
			}
			float score = Math.max(0f, (1 + cosine) / 2);
			// A decay of 1 compares every vector: exact, see FaceVectors.
			Query similar = new FloatVectorSimilarityQuery(VECTOR, query, score, 1f, null);
			return rows(searcher.createWeight(searcher.rewrite(similar), ScoreMode.COMPLETE_NO_SCORES, 1f), searcher);
		});
	}

	/** The ids of the rows of the documents the given weight matches. */
	private static long[] rows(Weight weight, org.apache.lucene.search.IndexSearcher searcher) throws IOException {
		List<Long> result = new ArrayList<>();
		for (LeafReaderContext leaf : searcher.getIndexReader().leaves()) {
			Scorer scorer = weight.scorer(leaf);
			if (scorer == null) {
				continue;
			}
			Bits live = leaf.reader().getLiveDocs();
			NumericDocValues rows = leaf.reader().getNumericDocValues(ROW);
			if (rows == null) {
				continue;
			}
			DocIdSetIterator docs = scorer.iterator();
			for (int doc = docs.nextDoc(); doc != DocIdSetIterator.NO_MORE_DOCS; doc = docs.nextDoc()) {
				if ((live == null || live.get(doc)) && rows.advanceExact(doc)) {
					result.add(Long.valueOf(rows.longValue()));
				}
			}
		}
		long[] array = new long[result.size()];
		for (int n = 0; n < array.length; n++) {
			array[n] = result.get(n).longValue();
		}
		return array;
	}

	/** How many faces this index holds vectors of. */
	public int size() {
		try {
			return search(searcher -> Integer.valueOf(searcher.count(new FieldExistsQuery(ROW)))).intValue();
		} catch (IOException ex) {
			return 0;
		}
	}
}
