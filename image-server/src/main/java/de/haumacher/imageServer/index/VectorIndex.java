/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer.index;

import java.io.IOException;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.BitSet;
import java.util.Collection;
import java.util.Comparator;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import org.apache.lucene.document.Document;
import org.apache.lucene.document.Field;
import org.apache.lucene.document.KnnFloatVectorField;
import org.apache.lucene.document.NumericDocValuesField;
import org.apache.lucene.document.StringField;
import org.apache.lucene.index.FieldInfo;
import org.apache.lucene.index.FieldInfos;
import org.apache.lucene.index.FloatVectorValues;
import org.apache.lucene.index.KnnVectorValues;
import org.apache.lucene.index.LeafReaderContext;
import org.apache.lucene.index.NumericDocValues;
import org.apache.lucene.index.ReaderUtil;
import org.apache.lucene.index.Term;
import org.apache.lucene.index.VectorSimilarityFunction;
import org.apache.lucene.search.ConstantScoreScorer;
import org.apache.lucene.search.ConstantScoreWeight;
import org.apache.lucene.search.DocIdSetIterator;
import org.apache.lucene.search.FieldExistsQuery;
import org.apache.lucene.search.IndexSearcher;
import org.apache.lucene.search.KnnFloatVectorQuery;
import org.apache.lucene.search.Query;
import org.apache.lucene.search.QueryVisitor;
import org.apache.lucene.search.ScoreDoc;
import org.apache.lucene.search.ScoreMode;
import org.apache.lucene.search.Scorer;
import org.apache.lucene.search.ScorerSupplier;
import org.apache.lucene.search.TermQuery;
import org.apache.lucene.search.TopDocs;
import org.apache.lucene.search.TwoPhaseIterator;
import org.apache.lucene.search.Weight;
import org.apache.lucene.util.BitSetIterator;
import org.apache.lucene.util.Bits;
import org.apache.lucene.util.FixedBitSet;

/**
 * The vectors of the content search of a space (issue #257) in a Lucene HNSW index, in
 * <code>.valbum/index/{@value #DIRECTORY_NAME}/</code> beside the H2 database and the text index of
 * the {@link SpaceIndex}, see issue #264 (slice 4).
 *
 * <h2>Layout</h2>
 *
 * <p>
 * One document per photograph that has both its vectors, keyed by the id of its row in H2 (the
 * table <code>photos</code> of the search), with <code>{@value #IMAGE}</code> and
 * <code>{@value #TEXT}</code> as {@link KnnFloatVectorField}s (dot product of normalised vectors,
 * which is their cosine), the id as a doc value (for the filter and the answer),
 * the path of its album (for a tree that goes), and a hash of what it was made of (for an album
 * fed again, which changes only what changed). Per album one more document, its <b>marker</b>,
 * which holds no vector: the stamp of what the album was fed from, committed together with its
 * vectors, so that a process killed before a commit loses both and feeds the album again.
 * </p>
 *
 * <p>
 * Who may see a photograph is not in here: a query is filtered by the ids of the rows the caller's
 * {@link de.haumacher.imageServer.SearchIndex.Visibility} and folder leave, the very set the other
 * criteria of the search are cut by, inside the vector query ({@link #nearest}); a rating or a
 * privacy changed is thus felt without the vectors being touched.
 * </p>
 *
 * <h2>Why a folder of its own</h2>
 *
 * <p>
 * Lucene updates a document only as a whole: vectors in the documents of the text would have every
 * changed description read the album's vectors, and every vector the album's text. And the two are
 * stamped differently: the text with the schema of H2, the vectors also with the model that made
 * them, whose change drops every vector and keeps every word. A folder of its own came into an
 * index of the build before without rewriting a single file of the text.
 * </p>
 *
 * <h2>Stamped</h2>
 *
 * <p>
 * Every commit carries {@link #FORMAT}, the generation of the H2 database the ids are of (another
 * one empties this index: its ids would name other photographs), and the stamp of the vectors it
 * holds ({@link #stamp()}: the embedder's model and the stamp of the texts, see
 * <code>ContentText#stamp</code>). A change of the stamp drops every vector ({@link #reset}).
 * Committed at most every {@link #COMMIT_MILLIS}, like the text, and when closed.
 * </p>
 *
 * <h2>HNSW</h2>
 *
 * <p>
 * Lucene's default format (<code>Lucene99HnswVectorsFormat</code>): 16 neighbours per node, a beam
 * of 100 while building. A custom one would have to be registered with Lucene's SPI by name to be
 * read again (and the server JAR merges Lucene's service files, see
 * <code>faq/search-index.md</code>), and at 256 dimensions and some 100 000 photographs the default
 * finds the true nearest ten nearly always; a larger graph costs memory for little.
 * </p>
 */
public final class VectorIndex extends VectorFolder {

	/** The folder below the {@link SpaceIndex#getDirectory() index folder} the vectors are kept in. */
	public static final String DIRECTORY_NAME = "vectors";

	/** The field of the image vector of a photograph. */
	public static final String IMAGE = "v_img";

	/** The field of the text vector of a photograph. */
	public static final String TEXT = "v_txt";

	/** The layout of the documents this build writes; an index of another one is emptied. */
	public static final int FORMAT = 1;

	private static final String PHOTO = "photo";

	private static final String HASH = "hash";

	/** A photograph with its vectors, as {@link #write} adds it. */
	public record Entry(long photo, long hash, float[] image, float[] text) {
		// A tuple.
	}

	/** A photograph found near a query, with how near: the weighted sum of its cosines. */
	public record Hit(long photo, float score) {
		// A pair.
	}

	private VectorIndex(Path folder, String label) {
		super(folder, label);
	}

	/**
	 * The vector index in the given folder, opened, created or rebuilt where needed; never fails,
	 * see {@link SpaceIndex}. One per folder and process, counted, like the text index.
	 *
	 * @param folder
	 *        Where the index lives, <code>null</code> for one in memory.
	 */
	static VectorIndex acquire(Path folder, String label) {
		return acquire(folder, label, VectorIndex::new, VectorIndex.class);
	}

	@Override
	protected int format() {
		return FORMAT;
	}

	@Override
	protected String kind() {
		return "vector index";
	}

	// --- Feeding. ---

	/** The photographs this index holds of the album at the given path, each with its hash. */
	public Map<Long, Long> photos(String path) throws IOException {
		return search(searcher -> {
			Map<Long, Long> result = new HashMap<>();
			Query query = new TermQuery(new Term(ALBUM, path));
			Weight weight = searcher.createWeight(searcher.rewrite(query), ScoreMode.COMPLETE_NO_SCORES, 1f);
			for (LeafReaderContext leaf : searcher.getIndexReader().leaves()) {
				Scorer scorer = weight.scorer(leaf);
				if (scorer == null) {
					continue;
				}
				Bits live = leaf.reader().getLiveDocs();
				NumericDocValues photos = leaf.reader().getNumericDocValues(PHOTO);
				NumericDocValues hashes = leaf.reader().getNumericDocValues(HASH);
				DocIdSetIterator docs = scorer.iterator();
				for (int doc = docs.nextDoc(); doc != DocIdSetIterator.NO_MORE_DOCS; doc = docs.nextDoc()) {
					if ((live == null || live.get(doc)) && photos != null && photos.advanceExact(doc)) {
						long hash = hashes != null && hashes.advanceExact(doc) ? hashes.longValue() : 0;
						result.put(Long.valueOf(photos.longValue()), Long.valueOf(hash));
					}
				}
			}
			return result;
		});
	}

	/**
	 * Feeds the album at the given path: the photographs of the given ids go, the given entries are
	 * added (or replace those of their ids), and its marker is set to the given stamp, all in the same
	 * commit. Searchable when this returns.
	 */
	public synchronized void write(String path, long stamp, Collection<Long> removed, Collection<Entry> added)
			throws IOException {
		if (_writer == null) {
			throw new IOException("The vector index of '" + _label + "' is not open.");
		}
		for (Long id : removed) {
			_writer.deleteDocuments(new Term(KEY, id.toString()));
		}
		for (Entry entry : added) {
			String key = Long.toString(entry.photo());
			float[] image = entry.image() == null ? null : normalized(entry.image());
			float[] text = entry.text() == null ? null : normalized(entry.text());
			if (image == null || text == null) {
				// A vector of nothing points nowhere: no photograph to find by it.
				_writer.deleteDocuments(new Term(KEY, key));
				continue;
			}
			Document document = new Document();
			document.add(new StringField(KEY, key, Field.Store.NO));
			document.add(new StringField(ALBUM, path, Field.Store.NO));
			document.add(new NumericDocValuesField(PHOTO, entry.photo()));
			document.add(new NumericDocValuesField(HASH, entry.hash()));
			document.add(new KnnFloatVectorField(IMAGE, image, VectorSimilarityFunction.DOT_PRODUCT));
			document.add(new KnnFloatVectorField(TEXT, text, VectorSimilarityFunction.DOT_PRODUCT));
			_writer.updateDocument(new Term(KEY, key), document);
		}
		putMarker(path, stamp);
		changed();
	}

	// --- Asking. ---

	/** Two photographs whose pictures are alike, see {@link #neighbours}: their ids and their cosine. */
	public record Link(long from, long to, float score) {
		// A triple.
	}

	/**
	 * What {@link #neighbours} found.
	 *
	 * @param described
	 *        How many of the photographs allowed have a picture's vector.
	 * @param links
	 *        Every pair found, once, the smaller id first.
	 */
	public record Neighbours(int described, List<Link> links) {
		// A pair.
	}

	/**
	 * The pairs of photographs among those of the given ids whose pictures are alike: each
	 * photograph's <code>k</code> nearest by {@link #IMAGE}, among the allowed alone (the ids are the
	 * filter inside each vector query, see {@link #nearest}), whose cosine to it is at least the
	 * given threshold. One query of the graph per photograph, never every pair: what keeps the
	 * overview of the same scenery (issue #257) bounded.
	 */
	public Neighbours neighbours(BitSet allowed, int k, float threshold) throws IOException {
		if (allowed.isEmpty() || k <= 0) {
			return new Neighbours(0, new ArrayList<>());
		}
		return search(searcher -> {
			List<LeafReaderContext> leaves = searcher.getIndexReader().leaves();
			FixedBitSet[] accepted = new FixedBitSet[leaves.size()];
			Map<Integer, Long> ids = new HashMap<>();
			List<Integer> docs = new ArrayList<>();
			List<float[]> vectors = new ArrayList<>();
			for (LeafReaderContext leaf : leaves) {
				FixedBitSet bits = new FixedBitSet(Math.max(1, leaf.reader().maxDoc()));
				accepted[leaf.ord] = bits;
				FloatVectorValues values = leaf.reader().getFloatVectorValues(IMAGE);
				NumericDocValues photos = leaf.reader().getNumericDocValues(PHOTO);
				if (values == null || photos == null) {
					continue;
				}
				Bits live = leaf.reader().getLiveDocs();
				KnnVectorValues.DocIndexIterator iterator = values.iterator();
				for (int doc = iterator.nextDoc(); doc != DocIdSetIterator.NO_MORE_DOCS; doc = iterator.nextDoc()) {
					if ((live != null && !live.get(doc)) || !photos.advanceExact(doc)) {
						continue;
					}
					long id = photos.longValue();
					if (id < 0 || id > Integer.MAX_VALUE || !allowed.get((int) id)) {
						continue;
					}
					bits.set(doc);
					int global = leaf.docBase + doc;
					ids.put(Integer.valueOf(global), Long.valueOf(id));
					docs.add(Integer.valueOf(global));
					vectors.add(values.vectorValue(iterator.index()).clone());
				}
			}
			Query filter = new Accepted(accepted);
			// The queries are independent, and a searcher answers them from several threads: half the
			// processors share them, the other half stay with the requests and the background.
			int threads = Math.max(1, Math.min(docs.size() / 256, Runtime.getRuntime().availableProcessors() / 2));
			List<List<Link>> found = new ArrayList<>();
			if (threads <= 1) {
				found.add(neighboursOf(searcher, filter, docs, ids, vectors, 0, 1, k, threshold));
			} else {
				java.util.concurrent.ExecutorService pool = java.util.concurrent.Executors.newFixedThreadPool(threads,
					runnable -> {
						Thread thread = new Thread(runnable, "vector-neighbours " + _label);
						thread.setDaemon(true);
						return thread;
					});
				try {
					List<java.util.concurrent.Future<List<Link>>> parts = new ArrayList<>();
					for (int part = 0; part < threads; part++) {
						int first = part;
						parts.add(pool.submit(
							() -> neighboursOf(searcher, filter, docs, ids, vectors, first, threads, k, threshold)));
					}
					for (java.util.concurrent.Future<List<Link>> part : parts) {
						found.add(part.get());
					}
				} catch (InterruptedException ex) {
					Thread.currentThread().interrupt();
					throw new IOException("Interrupted while comparing the pictures.", ex);
				} catch (java.util.concurrent.ExecutionException ex) {
					throw ex.getCause() instanceof IOException ? (IOException) ex.getCause() : new IOException(ex.getCause());
				} finally {
					pool.shutdownNow();
				}
			}
			List<Link> links = new ArrayList<>();
			for (List<Link> part : found) {
				links.addAll(part);
			}
			return new Neighbours(docs.size(), dedupe(links));
		});
	}

	/**
	 * The links of every <code>step</code>-th of the given documents from the given one on, see
	 * {@link #neighbours}.
	 */
	private static List<Link> neighboursOf(IndexSearcher searcher, Query filter, List<Integer> docs,
			Map<Integer, Long> ids, List<float[]> vectors, int first, int step, int k, float threshold)
			throws IOException {
		List<Link> links = new ArrayList<>();
		for (int n = first; n < docs.size(); n += step) {
			long from = ids.get(docs.get(n)).longValue();
			TopDocs found = searcher.search(new KnnFloatVectorQuery(IMAGE, vectors.get(n), k + 1, filter), k + 1);
			for (ScoreDoc hit : found.scoreDocs) {
				Long to = ids.get(Integer.valueOf(hit.doc));
				if (to == null || to.longValue() == from) {
					continue;
				}
				// The score of a dot product is (1 + cos) / 2.
				float cosine = 2 * hit.score - 1;
				if (cosine < threshold) {
					continue;
				}
				// Each pair once, the smaller id first, whichever of the two found the other.
				long other = to.longValue();
				links.add(from < other ? new Link(from, other, cosine) : new Link(other, from, cosine));
			}
		}
		return links;
	}

	/** The given links, each pair once (the higher cosine where the two found each other alike). */
	private static List<Link> dedupe(List<Link> links) {
		Map<String, Link> result = new LinkedHashMap<>();
		for (Link link : links) {
			result.merge(link.from() + ":" + link.to(), link, (a, b) -> a.score() >= b.score() ? a : b);
		}
		return new ArrayList<>(result.values());
	}

	/**
	 * The documents of the given sets, one per leaf: the filter of {@link #neighbours}, made once
	 * for all its queries. Answered as the sets themselves, so that a vector query takes them as
	 * they are instead of collecting a filter of its own for every photograph.
	 */
	private static final class Accepted extends Query {

		private final FixedBitSet[] _leaves;

		Accepted(FixedBitSet[] leaves) {
			_leaves = leaves;
		}

		@Override
		public Weight createWeight(IndexSearcher searcher, ScoreMode scoreMode, float boost) {
			return new ConstantScoreWeight(this, boost) {
				@Override
				public ScorerSupplier scorerSupplier(LeafReaderContext context) throws IOException {
					FixedBitSet bits = context.ord < _leaves.length ? _leaves[context.ord] : null;
					if (bits == null) {
						return null;
					}
					int cardinality = bits.cardinality();
					if (cardinality == 0) {
						return null;
					}
					return new DefaultScorerSupplier(
						new ConstantScoreScorer(score(), scoreMode, new BitSetIterator(bits, cardinality)));
				}

				@Override
				public boolean isCacheable(LeafReaderContext context) {
					return false;
				}
			};
		}

		@Override
		public String toString(String field) {
			return "accepted";
		}

		@Override
		public void visit(QueryVisitor visitor) {
			visitor.visitLeaf(this);
		}

		@Override
		public boolean equals(Object other) {
			return this == other;
		}

		@Override
		public int hashCode() {
			return System.identityHashCode(this);
		}
	}

	/** How many photographs this index holds vectors of. */
	public int size() {
		try {
			return search(searcher -> Integer.valueOf(searcher.count(new FieldExistsQuery(PHOTO)))).intValue();
		} catch (IOException ex) {
			return 0;
		}
	}

	/** The number of dimensions of the vectors held, <code>0</code> for none. */
	public int dimension() {
		try {
			return search(searcher -> {
				FieldInfo info = FieldInfos.getMergedFieldInfos(searcher.getIndexReader()).fieldInfo(IMAGE);
				return Integer.valueOf(info == null ? 0 : info.getVectorDimension());
			}).intValue();
		} catch (IOException ex) {
			return 0;
		}
	}

	/** The vector of the given field of the photograph of the given id, <code>null</code> for none. */
	public float[] vector(long photo, String field) throws IOException {
		return search(searcher -> {
			TopDocs found = searcher.search(new TermQuery(new Term(KEY, Long.toString(photo))), 1);
			if (found.scoreDocs.length == 0) {
				return null;
			}
			Map<Integer, float[]> vectors = vectors(searcher, List.of(Integer.valueOf(found.scoreDocs[0].doc)), field);
			return vectors.get(Integer.valueOf(found.scoreDocs[0].doc));
		});
	}

	/**
	 * The <code>k</code> photographs nearest to the given query among those of the given ids, the
	 * nearest first.
	 *
	 * <p>
	 * <b>Filtered inside the query.</b> The ids are the filter of each {@link KnnFloatVectorQuery}:
	 * the graph is walked through the photographs the filter accepts alone (or every accepted one
	 * is compared, where they are few), so that <code>k</code> photographs are found as long as
	 * <code>k</code> are allowed &mdash; never the nearest of all, cut down afterwards to the few
	 * the caller may see.
	 * </p>
	 *
	 * <p>
	 * With both weights, each field finds its <code>k</code> nearest, and every photograph found by
	 * either is scored by both: <code>imageWeight · cos(q, v_img) + textWeight · cos(q, v_txt)</code>,
	 * exactly. A photograph that is near by the weighted sum and among the nearest of neither field
	 * is missed; the weights are to be calibrated anyway (issue #257).
	 * </p>
	 *
	 * @param query
	 *        A vector of the model this index holds ({@link #stamp()}); normalised here. One of
	 *        another number of dimensions finds nothing.
	 * @param imageWeight
	 *        The weight of {@link #IMAGE}, <code>0</code> to leave it out.
	 * @param textWeight
	 *        The weight of {@link #TEXT}, <code>0</code> to leave it out.
	 * @param allowed
	 *        The ids of the photographs that may be found; none found outside them.
	 */
	public List<Hit> nearest(float[] query, float imageWeight, float textWeight, int k, BitSet allowed)
			throws IOException {
		List<Hit> result = new ArrayList<>();
		if (query == null || k <= 0 || allowed.isEmpty() || (imageWeight <= 0 && textWeight <= 0)) {
			return result;
		}
		float[] target = normalized(query);
		if (target == null) {
			return result;
		}
		Query filter = new Allowed(allowed);
		return search(searcher -> {
			FieldInfo info = FieldInfos.getMergedFieldInfos(searcher.getIndexReader()).fieldInfo(IMAGE);
			if (info == null || info.getVectorDimension() != target.length) {
				return result;
			}
			LinkedHashMap<Integer, float[]> candidates = new LinkedHashMap<>();
			for (String field : new String[] { IMAGE, TEXT }) {
				if ((IMAGE.equals(field) ? imageWeight : textWeight) <= 0) {
					continue;
				}
				TopDocs found = searcher.search(new KnnFloatVectorQuery(field, target, k, filter), k);
				for (ScoreDoc doc : found.scoreDocs) {
					candidates.put(Integer.valueOf(doc.doc), null);
				}
			}
			List<Integer> docs = new ArrayList<>(candidates.keySet());
			Map<Integer, Float> scores = new HashMap<>();
			for (String field : new String[] { IMAGE, TEXT }) {
				float weight = IMAGE.equals(field) ? imageWeight : textWeight;
				if (weight <= 0) {
					continue;
				}
				for (Map.Entry<Integer, float[]> entry : vectors(searcher, docs, field).entrySet()) {
					scores.merge(entry.getKey(), Float.valueOf(weight * dot(target, entry.getValue())), Float::sum);
				}
			}
			Map<Integer, Long> photos = photoIds(searcher, docs);
			for (Integer doc : docs) {
				Long photo = photos.get(doc);
				Float score = scores.get(doc);
				if (photo != null && score != null) {
					result.add(new Hit(photo.longValue(), score.floatValue()));
				}
			}
			result.sort(Comparator.comparingDouble((Hit hit) -> -hit.score()).thenComparingLong(Hit::photo));
			return result.size() > k ? new ArrayList<>(result.subList(0, k)) : result;
		});
	}

	/**
	 * The documents of the photographs of the given ids: the filter of a vector query, see
	 * {@link VectorIndex#nearest}. Read off the doc values of each segment, one look per document;
	 * a set of points of the ids (<code>LongPoint.newSetQuery</code>) was tried and costs all the ids
	 * in every segment: 600 ms for 100 000 allowed in 81 segments, against a few here.
	 */
	private static final class Allowed extends Query {

		private final BitSet _ids;

		Allowed(BitSet ids) {
			_ids = ids;
		}

		@Override
		public Weight createWeight(IndexSearcher searcher, ScoreMode scoreMode, float boost) {
			return new ConstantScoreWeight(this, boost) {
				@Override
				public ScorerSupplier scorerSupplier(LeafReaderContext context) throws IOException {
					NumericDocValues photos = context.reader().getNumericDocValues(PHOTO);
					if (photos == null) {
						return null;
					}
					TwoPhaseIterator matching = new TwoPhaseIterator(photos) {
						@Override
						public boolean matches() throws IOException {
							long id = photos.longValue();
							return id >= 0 && id <= Integer.MAX_VALUE && _ids.get((int) id);
						}

						@Override
						public float matchCost() {
							return 1;
						}
					};
					return new DefaultScorerSupplier(new ConstantScoreScorer(score(), scoreMode, matching));
				}

				@Override
				public boolean isCacheable(LeafReaderContext context) {
					// Asked once: the set is the caller's.
					return false;
				}
			};
		}

		@Override
		public String toString(String field) {
			return "allowed(" + _ids.cardinality() + ")";
		}

		@Override
		public void visit(QueryVisitor visitor) {
			visitor.visitLeaf(this);
		}

		@Override
		public boolean equals(Object other) {
			return this == other;
		}

		@Override
		public int hashCode() {
			return System.identityHashCode(this);
		}
	}

	/** The vectors of the given field of the given documents, by document. */
	private static Map<Integer, float[]> vectors(IndexSearcher searcher, List<Integer> docs, String field)
			throws IOException {
		Map<Integer, float[]> result = new HashMap<>();
		List<LeafReaderContext> leaves = searcher.getIndexReader().leaves();
		for (Map.Entry<Integer, List<Integer>> byLeaf : byLeaf(leaves, docs).entrySet()) {
			LeafReaderContext leaf = leaves.get(byLeaf.getKey().intValue());
			FloatVectorValues values = leaf.reader().getFloatVectorValues(field);
			if (values == null) {
				continue;
			}
			KnnVectorValues.DocIndexIterator iterator = values.iterator();
			for (Integer doc : byLeaf.getValue()) {
				int local = doc.intValue() - leaf.docBase;
				int at = iterator.docID() >= local ? iterator.docID() : iterator.advance(local);
				if (at == local) {
					result.put(doc, values.vectorValue(iterator.index()).clone());
				}
			}
		}
		return result;
	}

	/** The ids of the photographs of the given documents, by document. */
	private static Map<Integer, Long> photoIds(IndexSearcher searcher, List<Integer> docs) throws IOException {
		Map<Integer, Long> result = new HashMap<>();
		List<LeafReaderContext> leaves = searcher.getIndexReader().leaves();
		for (Map.Entry<Integer, List<Integer>> byLeaf : byLeaf(leaves, docs).entrySet()) {
			LeafReaderContext leaf = leaves.get(byLeaf.getKey().intValue());
			NumericDocValues photos = leaf.reader().getNumericDocValues(PHOTO);
			if (photos == null) {
				continue;
			}
			for (Integer doc : byLeaf.getValue()) {
				if (photos.advanceExact(doc.intValue() - leaf.docBase)) {
					result.put(doc, Long.valueOf(photos.longValue()));
				}
			}
		}
		return result;
	}

	/** The given documents by the leaf they are in, each list in ascending order. */
	private static Map<Integer, List<Integer>> byLeaf(List<LeafReaderContext> leaves, List<Integer> docs) {
		Map<Integer, List<Integer>> result = new TreeMap<>();
		List<Integer> sorted = new ArrayList<>(docs);
		sorted.sort(null);
		for (Integer doc : sorted) {
			result.computeIfAbsent(Integer.valueOf(ReaderUtil.subIndex(doc.intValue(), leaves)), key -> new ArrayList<>())
				.add(doc);
		}
		return result;
	}

	private static float dot(float[] left, float[] right) {
		if (right == null || right.length != left.length) {
			return 0;
		}
		double result = 0;
		for (int n = 0; n < left.length; n++) {
			result += left[n] * right[n];
		}
		return (float) result;
	}

}
