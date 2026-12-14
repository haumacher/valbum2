/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.faces.FaceCache;
import de.haumacher.imageServer.faces.FaceStore;
import de.haumacher.imageServer.faces.Recognition;
import de.haumacher.imageServer.index.FaceVectors;
import de.haumacher.imageServer.index.SpaceIndex;
import de.haumacher.imageServer.shared.model.AlbumInfo;
import de.haumacher.imageServer.shared.model.FaceState;
import de.haumacher.imageServer.shared.model.FaceTag;
import de.haumacher.imageServer.shared.model.ImagePart;
import java.io.File;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.Statement;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Random;
import java.util.Set;
import java.util.stream.Stream;

/**
 * The measurement of slice 1 of issue #341: the face store of a synthetic library of 100 000 faces
 * in 40 000 photographs and 800 albums, 200 persons and 600 prototypes, in the real
 * {@link SpaceIndex} on disk. Not part of the test run; run with <code>-Xmx1g</code>:
 *
 * <pre>
 * java -Xmx1g -cp target/classes:target/test-classes:&lt;dependencies&gt; de.haumacher.imageServer.MeasureFaceStore [folder]
 * </pre>
 *
 * <p>
 * The shape of the library: 60 % of the faces are of a named person, chosen Zipf-like (a family:
 * few persons in most photographs), the rest strangers; a face of a person is the person's centre
 * with noise (cosine to the centre about 0.6). Three faces of every person are confirmed (the
 * prototypes); 5 % of the faces of a person are confirmed where no detection is (a tag alone, which
 * takes its person in the photograph). The faces are handed to the recognition album by album as a
 * listing hands them in, first with the store off (the index of the build before: prototypes, no
 * faces), then with it on: the first fill.
 * </p>
 */
public final class MeasureFaceStore {

	private static final int DIM = 128;

	private static final double NOISE = 0.11;

	private final Random _random = new Random(341);

	private final int _faces;

	private final int _persons;

	private final int _albums;

	private final int _photosPerAlbum;

	private final Path _root;

	private float[][] _centres;

	/** Per album, per photograph, per face: the numbers (null for a tag alone), the person, the state. */
	private final List<List<List<float[]>>> _vectors = new ArrayList<>();

	private final List<List<List<String>>> _truth = new ArrayList<>();

	private final List<List<List<FaceState>>> _states = new ArrayList<>();

	private boolean _active;

	private SpaceIndex _index;

	private Recognition _recognition;

	private MeasureFaceStore(Path root, int faces, int photos, int albums, int persons) {
		_root = root;
		_faces = faces;
		_albums = albums;
		_photosPerAlbum = photos / albums;
		_persons = persons;
	}

	@SuppressWarnings("javadoc")
	public static void main(String[] args) throws Exception {
		Path root = Paths.get(args.length > 0 ? args[0] : "/tmp/measure-face-store");
		delete(root);
		Files.createDirectories(root);
		MeasureFaceStore measure = new MeasureFaceStore(root, 100_000, 40_000, 800, 200);
		measure.run();
		System.exit(0);
	}

	private void run() throws Exception {
		generate();
		open();
		long start = System.nanoTime();
		for (int album = 0; album < _albums; album++) {
			put(album);
		}
		report("prototypes (store off)", start);
		System.out.println("  prototypes: " + _recognition.size());

		close();
		// The build with the store: a restart, every album's faces not read yet.
		_active = true;
		open();
		store().settle();
		long lucene = store().timings()[3];
		start = System.nanoTime();
		for (int album = 0; album < _albums; album++) {
			put(album);
		}
		long h2 = System.nanoTime();
		_index.faceVectors().flush();
		report("first fill (H2 + Lucene, album by album)", start);
		System.out.printf("  of which Lucene: %d ms%n", store().timings()[3] - lucene);
		System.out.printf("  of which the last Lucene commit: %d ms%n", (System.nanoTime() - h2) / 1_000_000);
		store().settle();
		System.out.println("  faces: " + count("SELECT COUNT(*) FROM faces") + ", vectors: " + _index.faceVectors().size()
			+ ", matched faces: " + count("SELECT COUNT(*) FROM faces WHERE match <> ''"));
		searchRows();
		close();

		// Steady state.
		start = System.nanoTime();
		open();
		store().settle();
		report("reopen (prototypes loaded, vectors compared)", start);
		sizes();
		heap();

		Map<String, Long> byMatch = new LinkedHashMap<>();
		_index.read(connection -> {
			try (Statement statement = connection.createStatement(); ResultSet rows = statement
				.executeQuery("SELECT match, COUNT(*) FROM faces WHERE match <> '' GROUP BY match ORDER BY COUNT(*)")) {
				while (rows.next()) {
					byMatch.put(rows.getString(1), Long.valueOf(rows.getLong(2)));
				}
			}
			return null;
		}, null);
		List<String> ordered = new ArrayList<>(byMatch.keySet());
		String rare = ordered.get(0);
		String medium = ordered.get(ordered.size() / 2);
		String frequent = ordered.get(ordered.size() - 1);
		System.out.println("persons matched: " + ordered.size());
		for (String person : List.of(rare, medium, frequent)) {
			lookup(person, byMatch.get(person).longValue());
		}
		for (int round = 0; round < 5; round++) {
			long t = System.nanoTime();
			int persons = store().personsMatched("").size();
			System.out.printf("persons matched in the root: %d in %.1f ms%n", persons, (System.nanoTime() - t) / 1e6);
		}
		for (int round = 0; round < 3; round++) {
			long t = System.nanoTime();
			int persons = store().personsMatched("album0012").size();
			System.out.printf("persons matched in one album: %d in %.1f ms%n", persons, (System.nanoTime() - t) / 1e6);
		}

		explainJoin(frequent);
		for (int round = 0; round < 3; round++) {
			long t = System.nanoTime();
			int persons = store().personsMatched("album0012").size();
			long t1 = System.nanoTime();
			int below = store().personsMatched("").size();
			System.out.printf("persons matched in one album: %d in %.1f ms (whole library %d)%n", persons, (t1 - t) / 1e6,
				below);
		}

		scans(frequent);
		searches(rare, medium, frequent);

		for (String person : List.of(rare, frequent)) {
			naming(person);
		}

		for (int round = 0; round < 2; round++) {
			long writes = store().writes();
			long[] before = store().timings();
			start = System.nanoTime();
			store().judgeAllLater();
			store().settle();
			report("full re-judge (a change of the rule)", start);
			long[] after = store().timings();
			System.out.println("  writes: " + (store().writes() - writes) + "; read " + (after[0] - before[0]) + " ms, judge "
				+ (after[1] - before[1]) + " ms, write " + (after[2] - before[2]) + " ms");
		}

		// A request while the background is busy.
		int[] rareFace = undecidedFaceOf(rare);
		int[] frequentFace = undecidedFaceOf(frequent);
		_states.get(frequentFace[0]).get(frequentFace[1]).set(frequentFace[2], FaceState.CONFIRMED);
		put(frequentFace[0]);
		busy("while the frequent person's naming is judged", rareFace);
		_states.get(frequentFace[0]).get(frequentFace[1]).set(frequentFace[2], FaceState.UNDECIDED);
		put(frequentFace[0]);
		store().settle();
		store().judgeAllLater();
		busy("while everything is judged again", rareFace);
		heap();
		close();
		albumAnswers();
	}

	/**
	 * The album answer of slice 3 of issue #341 for albums of 50, 500 and 5 000 faces, written to
	 * disk as the server writes them: from the store, and judged from the album's caches as before.
	 */
	private void albumAnswers() throws Exception {
		de.haumacher.imageServer.faces.FaceDetection
			.setDetector(preview -> new de.haumacher.imageServer.faces.FaceDetection.Result(1, 1, List.of()));
		_index = SpaceIndex.open(_root);
		de.haumacher.imageServer.faces.FaceIndex faces = new de.haumacher.imageServer.faces.FaceIndex(_root, true, _index);
		faces.recognition().faceStore().settle();
		List<Recognition.Prototype> prototypes = new ArrayList<>();
		for (int album = 0; album < _albums; album++) {
			for (int photo = 0; photo < _photosPerAlbum; photo++) {
				for (int n = 0; n < _truth.get(album).get(photo).size(); n++) {
					float[] vector = _vectors.get(album).get(photo).get(n);
					if (vector != null && _states.get(album).get(photo).get(n) == FaceState.CONFIRMED) {
						prototypes.add(new Recognition.Prototype(_truth.get(album).get(photo).get(n), vector));
					}
				}
			}
		}
		de.haumacher.imageServer.faces.FaceIndex judged = new de.haumacher.imageServer.faces.FaceIndex(_root, true);
		judged.recognition().put(new File(_root.toFile(), "prototypes"), prototypes);
		for (int count : new int[] { 50, 500, 5000 }) {
			String name = "answer" + count;
			File folder = writeAlbum(name, count);
			faces.recognition().refresh(folder);
			faces.recognition().faceStore().settle();
			AlbumInfo album = sidecar(folder);
			faces.derive(album, folder, null);
			for (int round = 0; round < 4; round++) {
				int reads = faces.cacheReads();
				long judgements = Recognition.judgements();
				long t = System.nanoTime();
				faces.derive(album, folder, null, true, false);
				long t1 = System.nanoTime();
				long judgedPlain = Recognition.judgements() - judgements;
				faces.derive(album, folder, null, true, true);
				long t2 = System.nanoTime();
				int rows = faces.recognition().faceStore().facesOf(name).size();
				long t3 = System.nanoTime();
				judged.derive(album, folder, null, true, true);
				long t4 = System.nanoTime();
				System.out.printf("album of %d faces: plain from the store %.1f ms (%s, %d photographs judged), with candidates "
					+ "%.1f ms (its rows alone %.1f ms for %d); judged from the caches with candidates, as before, %.1f ms%n",
					count, (t1 - t) / 1e6, faces.cacheReads() == reads ? "no cache read" : "CACHE READ", judgedPlain,
					(t2 - t1) / 1e6, (t3 - t2) / 1e6, rows, (t4 - t3) / 1e6);
			}
		}
		judged.shutdown();
		faces.shutdown();
		_index.close();
	}

	/** Writes an album of about the given number of faces as the server writes one, see TestFaceStore. */
	private File writeAlbum(String name, int count) throws Exception {
		File folder = new File(_root.toFile(), name);
		folder.mkdirs();
		de.haumacher.imageServer.upload.HashCache hashes = new de.haumacher.imageServer.upload.HashCache(folder);
		FaceCache cache = new FaceCache(folder);
		AlbumInfo info = AlbumInfo.create();
		int made = 0;
		for (int photo = 0; made < count; photo++) {
			String file = String.format("IMG_%05d.jpg", photo);
			byte[] contents = (name + "/" + file).getBytes(java.nio.charset.StandardCharsets.UTF_8);
			Files.write(new File(folder, file).toPath(), contents);
			String hash = de.haumacher.imageServer.upload.HashCache.sha256(contents);
			hashes.put(new File(folder, file), hash);
			List<FaceCache.Face> found = new ArrayList<>();
			for (int n = 0; n < 1 + photo % 4 && made < count; n++, made++) {
				float[] vector = _random.nextDouble() < 0.6 ? around(_centres[_random.nextInt(_persons)], NOISE) : gauss();
				found.add(new FaceCache.Face(0.02 + 0.24 * n, 0.1, 0.2, 0.2, 0.99, vector));
			}
			cache.put(hash, found);
			// As the detection writes it down, see issue #142.
			cache.putExif(hash, 1);
			info.addPart(ImagePart.create().setName(file));
		}
		hashes.flush();
		cache.flush();
		try (java.io.Writer out = Files.newBufferedWriter(new File(folder, "index.json").toPath());
				de.haumacher.msgbuf.json.JsonWriter json =
					new de.haumacher.msgbuf.json.JsonWriter(new de.haumacher.msgbuf.server.io.WriterAdapter(out))) {
			info.writeTo(json);
		}
		return folder;
	}

	private static AlbumInfo sidecar(File folder) throws IOException {
		try (java.io.Reader in = Files.newBufferedReader(new File(folder, "index.json").toPath())) {
			return (AlbumInfo) de.haumacher.imageServer.shared.model.Resource.readResource(
				new de.haumacher.msgbuf.json.JsonReader(new de.haumacher.msgbuf.server.io.ReaderAdapter(in)));
		}
	}

	/**
	 * Names and un-names the given face again and again while the background works, and reports the
	 * longest request.
	 */
	private void busy(String what, int[] face) throws Exception {
		long started = System.nanoTime();
		long longest = 0;
		int requests = 0;
		long retries = store().retries();
		// Spaced as a person clicks, not as fast as a loop can.
		for (int round = 0; round < 20; round++) {
			_states.get(face[0]).get(face[1]).set(face[2], round % 2 == 0 ? FaceState.CONFIRMED : FaceState.UNDECIDED);
			long t = System.nanoTime();
			put(face[0]);
			longest = Math.max(longest, System.nanoTime() - t);
			requests++;
			Thread.sleep(50);
		}
		long loop = System.nanoTime() - started;
		store().settle();
		long all = System.nanoTime() - started;
		System.out.printf("requests %s: %d, the longest %.1f ms (requests for %d ms, background done after %d ms, %d batches "
			+ "judged again)%n", what, requests, longest / 1e6, loop / 1_000_000, all / 1_000_000,
			store().retries() - retries);
		if (_states.get(face[0]).get(face[1]).get(face[2]) == FaceState.CONFIRMED) {
			_states.get(face[0]).get(face[1]).set(face[2], FaceState.UNDECIDED);
			put(face[0]);
			store().settle();
		}
	}

	/**
	 * The search of slice 2 of issue #341: the person criterion through {@link SearchIndex}, as the
	 * search request asks it (the album of every match then filters it, which is not measured here),
	 * and the persons of the options of the whole library.
	 */
	private void searches(String rare, String medium, String frequent) {
		SearchIndex search = new SearchIndex(_root, _index, path -> null, () -> -1, () -> true);
		search.setSyncOnRequest(Boolean.FALSE);
		search.setFaces(store());
		PathInfo root = new PathInfo(_root);
		for (String person : List.of(rare, medium, frequent)) {
			de.haumacher.imageServer.shared.model.SearchQuery query = TestSavedSearch.and(TestSavedSearch.person(person));
			for (int round = 0; round < 4; round++) {
				long t = System.nanoTime();
				int found = search.find(root, query, null, SearchIndex.Visibility.ALL).size();
				System.out.printf("search %s: %d photographs in %.1f ms%n", person, found, (System.nanoTime() - t) / 1e6);
			}
		}
		de.haumacher.imageServer.shared.model.SearchQuery not = TestSavedSearch.and(
			de.haumacher.imageServer.shared.model.SearchNot.create().setCriterion(TestSavedSearch.person(frequent)));
		for (int round = 0; round < 4; round++) {
			long t = System.nanoTime();
			int found = search.find(root, not, null, SearchIndex.Visibility.ALL).size();
			System.out.printf("search not %s: %d photographs in %.1f ms%n", frequent, found, (System.nanoTime() - t) / 1e6);
		}
		for (int round = 0; round < 4; round++) {
			long t = System.nanoTime();
			List<Long> ids = new ArrayList<>();
			for (PhotoSearch.Match match : search.find(root, null, null, SearchIndex.Visibility.ALL)) {
				ids.add(Long.valueOf(match.getId()));
			}
			long t1 = System.nanoTime();
			SearchIndex.Facets facets = search.facets(ids);
			System.out.printf("options of the root: %d persons of %d photographs in %.1f ms (the photographs %.1f ms)%n",
				facets._persons.size(), ids.size(), (System.nanoTime() - t) / 1e6, (t1 - t) / 1e6);
		}
		options(search, root);
		search.close();
	}

	/**
	 * The persons the options offer to a caller who sees a twentieth of the library (the photographs
	 * of the first 40 albums public, the rest private), at the root and in one album; with the persons
	 * found by a join of the rows and person by person.
	 */
	private void options(SearchIndex search, PathInfo root) {
		_index.write(connection -> {
			try (Statement statement = connection.createStatement()) {
				statement.executeUpdate("UPDATE photos SET privacy = 2");
				statement.executeUpdate("UPDATE photos SET privacy = 0 WHERE album IN "
					+ "(SELECT id FROM albums WHERE path < 'album0040')");
			}
		});
		SearchIndex.Visibility guest = new SearchIndex.Visibility(de.haumacher.imageServer.auth.Privacy.PUBLIC,
			de.haumacher.imageServer.auth.Ratings.MIN, "");
		PathInfo album = new PathInfo(_root, Paths.get("album0500"));
		for (Object[] what : new Object[][] { { "root, a twentieth visible", root, guest },
			{ "one album, all visible", album, SearchIndex.Visibility.ALL },
			{ "root, all visible", root, SearchIndex.Visibility.ALL } }) {
			for (int joinRows : new int[] { Integer.MAX_VALUE, 0 }) {
				SearchIndex.JOIN_ROWS = joinRows;
				for (int round = 0; round < 3; round++) {
					long t = System.nanoTime();
					List<Long> ids = new ArrayList<>();
					for (PhotoSearch.Match match : search.find((PathInfo) what[1], null, null, (SearchIndex.Visibility) what[2])) {
						ids.add(Long.valueOf(match.getId()));
					}
					long t1 = System.nanoTime();
					int persons = search.facets(ids)._persons.size();
					System.out.printf("options of %s (%s): %d persons of %d photographs in %.1f ms (the photographs %.1f ms)%n",
						what[0], joinRows == 0 ? "person by person" : "joined", persons, ids.size(),
						(System.nanoTime() - t) / 1e6, (t1 - t) / 1e6);
				}
			}
		}
		SearchIndex.JOIN_ROWS = 8192;
		_index.write(connection -> {
			try (Statement statement = connection.createStatement()) {
				statement.executeUpdate("UPDATE photos SET privacy = 0");
			}
		});
	}

	/** The plan of the lookup joined to the photographs of the search. */
	private void explainJoin(String person) {
		_index.read(connection -> {
			try (PreparedStatement explain = connection.prepareStatement("EXPLAIN ANALYZE SELECT DISTINCT p.id FROM "
				+ "TABLE(x VARCHAR = ?) t JOIN faces f ON f.match = t.x JOIN albums a ON a.path = f.album "
				+ "JOIN photos p ON p.album = a.id AND p.name = f.name ORDER BY p.id")) {
				explain.setObject(1, new String[] { person });
				try (ResultSet rows = explain.executeQuery()) {
					while (rows.next()) {
						System.out.println("plan of the joined lookup:\n" + rows.getString(1));
					}
				}
			}
			return null;
		}, null);
	}

	/** Every vector compared with one: in Lucene, read from H2, and in an array on the heap. */
	private void scans(String person) {
		int[] where = undecidedFaceOf(person);
		float[] target = normalised(_vectors.get(where[0]).get(where[1]).get(where[2]));
		float radius = (float) (Recognition.threshold() - Recognition.margin() - 1e-4);
		FaceVectors vectors = _index.faceVectors();
		Set<Long> lucene = new HashSet<>();
		for (int round = 0; round < 5; round++) {
			long t = System.nanoTime();
			long[] found;
			try {
				found = vectors.within(target, radius);
			} catch (IOException ex) {
				throw new IllegalStateException(ex);
			}
			System.out.printf("scan in Lucene (flat): %d faces in %.1f ms%n", found.length, (System.nanoTime() - t) / 1e6);
			lucene.clear();
			for (long id : found) {
				lucene.add(Long.valueOf(id));
			}
		}
		long t = System.nanoTime();
		Set<Long> exact = exact(target, radius);
		System.out.printf("scan read from H2: %d faces in %.1f ms; Lucene missed %d, found %d more%n", exact.size(),
			(System.nanoTime() - t) / 1e6, difference(exact, lucene), difference(lucene, exact));
		// All of them on the heap, as the plain alternative.
		List<float[]> all = new ArrayList<>();
		_index.read(connection -> {
			try (Statement statement = connection.createStatement();
					ResultSet rows = statement.executeQuery("SELECT embedding FROM faces WHERE embedding IS NOT NULL")) {
				while (rows.next()) {
					all.add(normalised(floats(rows.getBytes(1))));
				}
			}
			return null;
		}, null);
		float[] flat = new float[all.size() * DIM];
		for (int n = 0; n < all.size(); n++) {
			System.arraycopy(all.get(n), 0, flat, n * DIM, DIM);
		}
		all.clear();
		for (int round = 0; round < 5; round++) {
			t = System.nanoTime();
			int found = 0;
			for (int n = 0; n < flat.length; n += DIM) {
				float dot = 0;
				for (int d = 0; d < DIM; d++) {
					dot += target[d] * flat[n + d];
				}
				if (dot >= radius) {
					found++;
				}
			}
			System.out.printf("scan of an array on the heap (%.1f MB): %d faces in %.1f ms%n", flat.length * 4 / 1e6, found,
				(System.nanoTime() - t) / 1e6);
		}
	}

	private static int difference(Set<Long> one, Set<Long> other) {
		int result = 0;
		for (Long id : one) {
			if (!other.contains(id)) {
				result++;
			}
		}
		return result;
	}

	// --- The library. ---

	private void generate() {
		_centres = new float[_persons][];
		for (int p = 0; p < _persons; p++) {
			_centres[p] = normalised(gauss());
		}
		double[] zipf = new double[_persons];
		double sum = 0;
		for (int p = 0; p < _persons; p++) {
			sum += 1.0 / (p + 1);
			zipf[p] = sum;
		}
		int[] protos = new int[_persons];
		int made = 0;
		for (int album = 0; album < _albums; album++) {
			List<List<float[]>> vectors = new ArrayList<>();
			List<List<String>> truth = new ArrayList<>();
			List<List<FaceState>> states = new ArrayList<>();
			for (int photo = 0; photo < _photosPerAlbum; photo++) {
				List<float[]> v = new ArrayList<>();
				List<String> t = new ArrayList<>();
				List<FaceState> s = new ArrayList<>();
				int k = 1 + _random.nextInt(4);
				for (int n = 0; n < k && made < _faces; n++, made++) {
					if (_random.nextDouble() < 0.6) {
						double u = _random.nextDouble() * sum;
						int p = 0;
						while (zipf[p] < u) {
							p++;
						}
						if (_random.nextDouble() < 0.05) {
							// Confirmed where nothing was detected: a tag alone.
							v.add(null);
							t.add("p" + p);
							s.add(FaceState.CONFIRMED);
							continue;
						}
						v.add(around(_centres[p], NOISE));
						t.add("p" + p);
						// The first three faces met of a person are confirmed: the prototypes, spread over the
						// library.
						if (protos[p] < 3 && _random.nextInt(10) == 0) {
							protos[p]++;
							s.add(FaceState.CONFIRMED);
						} else {
							s.add(FaceState.UNDECIDED);
						}
					} else {
						v.add(gauss());
						t.add("");
						s.add(FaceState.UNDECIDED);
					}
				}
				vectors.add(v);
				truth.add(t);
				states.add(s);
			}
			_vectors.add(vectors);
			_truth.add(truth);
			_states.add(states);
		}
		// Persons not met three times by chance: confirmed where they are.
		for (int album = 0; album < _albums; album++) {
			for (int photo = 0; photo < _photosPerAlbum; photo++) {
				for (int n = 0; n < _truth.get(album).get(photo).size(); n++) {
					String person = _truth.get(album).get(photo).get(n);
					if (person.isEmpty() || _vectors.get(album).get(photo).get(n) == null) {
						continue;
					}
					int p = Integer.parseInt(person.substring(1));
					if (protos[p] < 3 && _states.get(album).get(photo).get(n) == FaceState.UNDECIDED) {
						protos[p]++;
						_states.get(album).get(photo).set(n, FaceState.CONFIRMED);
					}
				}
			}
		}
		int prototypes = 0;
		for (int p : protos) {
			prototypes += p;
		}
		System.out.println("generated " + made + " faces, " + (_albums * _photosPerAlbum) + " photographs, " + _albums
			+ " albums, " + _persons + " persons, " + prototypes + " prototypes");
	}

	private String path(int album) {
		return String.format("album%04d", album);
	}

	private File folder(int album) {
		return _root.resolve(path(album)).toFile();
	}

	private static String name(int photo) {
		return String.format("IMG_%05d.jpg", photo);
	}

	/** Hands the album in as a listing does. */
	private void put(int album) {
		AlbumInfo info = AlbumInfo.create();
		FaceCache cache = new FaceCache(folder(album));
		Map<String, String> hashes = new HashMap<>();
		List<List<float[]>> vectors = _vectors.get(album);
		for (int photo = 0; photo < vectors.size(); photo++) {
			String name = name(photo);
			String hash = "h" + album + "-" + photo;
			hashes.put(name, hash);
			List<FaceCache.Face> faces = new ArrayList<>();
			List<FaceTag> tags = new ArrayList<>();
			for (int n = 0; n < vectors.get(photo).size(); n++) {
				float[] vector = vectors.get(photo).get(n);
				FaceState state = _states.get(album).get(photo).get(n);
				double x = 0.02 + 0.24 * n;
				if (vector == null) {
					tags.add(FaceTag.create().setX(x).setY(0.7).setW(0.1).setH(0.1)
						.setPerson(_truth.get(album).get(photo).get(n)).setState(FaceState.CONFIRMED));
					continue;
				}
				faces.add(new FaceCache.Face(x, 0.1, 0.2, 0.2, 0.99, vector));
				if (state == FaceState.CONFIRMED) {
					tags.add(FaceTag.create().setX(x).setY(0.1).setW(0.2).setH(0.2)
						.setPerson(_truth.get(album).get(photo).get(n)).setState(FaceState.CONFIRMED));
				}
			}
			cache.put(hash, faces);
			info.addPart(ImagePart.create().setName(name).setTags(tags));
		}
		_recognition.observe(folder(album), info, cache, hashes);
	}

	/** The rows the search would hold of the photographs, for the joined lookup. */
	private void searchRows() {
		_index.write(connection -> {
			try (PreparedStatement album = connection.prepareStatement("INSERT INTO albums (path, folder_stamp, "
				+ "sidecar_stamp, record_stamp, waiting_epoch, closed, text_seq) VALUES (?, 0, 0, 0, -1, FALSE, 0)",
				Statement.RETURN_GENERATED_KEYS);
					PreparedStatement photo = connection.prepareStatement("INSERT INTO photos (album, name, taken, "
						+ "rating, privacy, camera, video) VALUES (?, ?, 0, 0, 0, '', FALSE)")) {
				for (int n = 0; n < _albums; n++) {
					album.setString(1, path(n));
					album.executeUpdate();
					long id;
					try (ResultSet keys = album.getGeneratedKeys()) {
						keys.next();
						id = keys.getLong(1);
					}
					for (int p = 0; p < _photosPerAlbum; p++) {
						photo.setLong(1, id);
						photo.setString(2, name(p));
						photo.addBatch();
					}
					photo.executeBatch();
				}
			}
		});
	}

	// --- Measuring. ---

	private void lookup(String person, long faces) {
		for (int round = 0; round < 6; round++) {
			long t = System.nanoTime();
			int photographs = store().matched(List.of(person)).size();
			long t1 = System.nanoTime();
			int ids = store().matchedPhotoIds(List.of(person)).length;
			long t2 = System.nanoTime();
			System.out.printf("lookup %s (%d faces matched): %d photographs in %.1f ms; joined to photos.id: %d in %.1f ms%n",
				person, faces, photographs, (t1 - t) / 1e6, ids, (t2 - t1) / 1e6);
		}
	}

	/** Names an undecided face of the given person, then takes the name back. */
	private void naming(String person) throws Exception {
		int[] where = undecidedFaceOf(person);
		int album = where[0];
		int photo = where[1];
		int n = where[2];
		float[] vector = _vectors.get(album).get(photo).get(n);
		for (int round = 0; round < 3; round++) {
			for (FaceState state : new FaceState[] { FaceState.CONFIRMED, FaceState.UNDECIDED }) {
				_states.get(album).get(photo).set(n, state);
				long[] before = store().timings();
				long t = System.nanoTime();
				put(album);
				long request = System.nanoTime() - t;
				long lucene = store().timings()[3] - before[3];
				t = System.nanoTime();
				store().settle();
				long background = System.nanoTime() - t;
				long[] after = store().timings();
				System.out.printf(
					"%s %s: request (its album) %.1f ms (Lucene %d ms), background %.1f ms (read %d, judge %d, write %d ms): %s%n",
					state == FaceState.CONFIRMED ? "naming" : "taken back", person, request / 1e6, lucene, background / 1e6,
					after[0] - before[0], after[1] - before[1], after[2] - before[2], store().lastNaming());
			}
		}
	}

	private int[] undecidedFaceOf(String person) {
		for (int album = _albums / 2; album < _albums; album++) {
			for (int photo = 0; photo < _photosPerAlbum; photo++) {
				for (int n = 0; n < _truth.get(album).get(photo).size(); n++) {
					if (person.equals(_truth.get(album).get(photo).get(n))
						&& _states.get(album).get(photo).get(n) == FaceState.UNDECIDED
						&& _vectors.get(album).get(photo).get(n) != null) {
						return new int[] { album, photo, n };
					}
				}
			}
		}
		throw new IllegalStateException("No undecided face of " + person);
	}

	/** The ids of the rows of every face whose cosine to the given vector reaches the radius. */
	private Set<Long> exact(float[] vector, float radius) {
		float[] target = normalised(vector);
		Set<Long> result = new HashSet<>();
		_index.read(connection -> {
			try (Statement statement = connection.createStatement();
					ResultSet rows = statement.executeQuery("SELECT id, embedding FROM faces WHERE embedding IS NOT NULL")) {
				while (rows.next()) {
					float[] other = normalised(floats(rows.getBytes(2)));
					double dot = 0;
					for (int d = 0; d < DIM; d++) {
						dot += target[d] * other[d];
					}
					if (dot >= radius) {
						result.add(Long.valueOf(rows.getLong(1)));
					}
				}
			}
			return null;
		}, null);
		return result;
	}

	private void sizes() throws IOException {
		Path directory = SpaceIndex.directoryOf(_root);
		long h2 = 0;
		long lucene = 0;
		try (Stream<Path> files = Files.walk(directory)) {
			for (Path file : (Iterable<Path>) files::iterator) {
				if (!Files.isRegularFile(file)) {
					continue;
				}
				if (file.startsWith(directory.resolve(FaceVectors.DIRECTORY_NAME))) {
					lucene += Files.size(file);
				} else if (file.getFileName().toString().startsWith(SpaceIndex.DATABASE_NAME + ".")) {
					h2 += Files.size(file);
				}
			}
		}
		System.out.printf("on disk: H2 %.1f MB (all of the index), face vectors %.1f MB%n", h2 / 1e6, lucene / 1e6);
	}

	private void heap() {
		for (int n = 0; n < 3; n++) {
			System.gc();
		}
		Runtime runtime = Runtime.getRuntime();
		long generator = 0;
		for (List<List<float[]>> album : _vectors) {
			for (List<float[]> photo : album) {
				for (float[] vector : photo) {
					generator += vector == null ? 0 : 16 + 4L * vector.length;
				}
			}
		}
		System.out.printf("heap used %.1f MB (of which the generator's own vectors about %.1f MB), max %.1f MB%n",
			(runtime.totalMemory() - runtime.freeMemory()) / 1e6, generator / 1e6, runtime.maxMemory() / 1e6);
	}

	private void report(String what, long start) {
		System.out.printf("%s: %d ms%n", what, (System.nanoTime() - start) / 1_000_000);
	}

	private long count(String sql) {
		return _index.read(connection -> {
			try (Statement statement = connection.createStatement(); ResultSet rows = statement.executeQuery(sql)) {
				rows.next();
				return Long.valueOf(rows.getLong(1));
			}
		}, Long.valueOf(-1)).longValue();
	}

	private void open() {
		_index = SpaceIndex.open(_root);
		_recognition = new Recognition(_root, _index, () -> _active);
	}

	private void close() {
		store().close();
		_index.close();
	}

	private FaceStore store() {
		return _recognition.faceStore();
	}

	// --- Numbers. ---

	private float[] gauss() {
		float[] result = new float[DIM];
		for (int n = 0; n < DIM; n++) {
			result[n] = (float) _random.nextGaussian();
		}
		return result;
	}

	private float[] around(float[] centre, double noise) {
		float[] result = new float[DIM];
		for (int n = 0; n < DIM; n++) {
			result[n] = (float) (centre[n] + noise * _random.nextGaussian());
		}
		return result;
	}

	private static float[] normalised(float[] vector) {
		double norm = 0;
		for (float value : vector) {
			norm += value * value;
		}
		norm = Math.sqrt(norm);
		float[] result = new float[vector.length];
		for (int n = 0; n < vector.length; n++) {
			result[n] = (float) (vector[n] / norm);
		}
		return result;
	}

	private static float[] floats(byte[] bytes) {
		java.nio.ByteBuffer buffer = java.nio.ByteBuffer.wrap(bytes).order(java.nio.ByteOrder.LITTLE_ENDIAN);
		float[] result = new float[bytes.length / 4];
		for (int n = 0; n < result.length; n++) {
			result[n] = buffer.getFloat();
		}
		return result;
	}

	private static void delete(Path path) throws IOException {
		if (!Files.exists(path)) {
			return;
		}
		try (Stream<Path> files = Files.walk(path)) {
			files.sorted(Comparator.reverseOrder()).map(Path::toFile).forEach(File::delete);
		}
	}
}
