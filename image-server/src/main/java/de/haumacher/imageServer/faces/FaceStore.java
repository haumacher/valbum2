/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer.faces;

import de.haumacher.imageServer.index.FaceVectors;
import de.haumacher.imageServer.index.SpaceIndex;
import de.haumacher.imageServer.shared.model.AlbumInfo;
import de.haumacher.imageServer.shared.model.FaceInfo;
import de.haumacher.imageServer.shared.model.FaceState;
import de.haumacher.imageServer.shared.model.FaceTag;
import de.haumacher.imageServer.shared.model.ImagePart;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collection;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeSet;
import java.util.concurrent.Future;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.ScheduledThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicLong;
import java.util.function.BooleanSupplier;
import java.util.logging.Level;
import java.util.logging.Logger;

/**
 * Every face detected in a space and the person the recognition suggests for it, kept in the index
 * of the space, see issue #341: <em>pay when something changes, never when somebody asks.</em>
 *
 * <h2>What is kept</h2>
 *
 * <p>
 * A row per face of every album the {@link Recognition} read — in the table <code>faces</code> of
 * {@link SpaceIndex}, beside the prototypes and filled by the very same read of the album
 * ({@link Recognition#refresh(java.io.File)}, a listing, a decision, a move): its photograph and
 * number (the number the album answer gives it, see {@link FaceTags}), its box, its decision as the
 * album stores it (state and person id, never resolved), its cluster, its numbers, and its
 * <b>match</b>: the person {@link Recognition.Match#assign} suggests for it, merges resolved, empty
 * for a decided face and where nobody passes the rule. A stored tag no detection matched is a row
 * too, without numbers: it is what makes the persons confirmed in a photograph readable here, so
 * judging a photograph reads nothing but its rows. What the album's rows were read from is in the
 * hash of <code>face_albums.faces</code> ({@link Album#hash()}): a listing compares it in memory and
 * writes nothing where nothing differs; <code>NULL</code> (an index of the build before) reads as
 * "not read yet" and the walk fills it.
 * </p>
 *
 * <p>
 * The numbers of every detected face are also in {@link FaceVectors}, a flat Lucene folder of the
 * space, keyed by the id of the row; its marker of an album carries the same hash, and an album
 * whose marker differs from H2 (a process killed between the two commits, a folder dropped) is fed
 * again from H2 by the background ({@link #loaded()}). Like every table of the index, nothing here
 * is a truth: <code>index.json</code> holds the decisions, the album's {@link FaceCache} the
 * detections. Nothing of it goes into a sidecar or an album folder, and a space that looks for no
 * faces keeps nothing here ({@link #isActive()}).
 * </p>
 *
 * <h2>How the matches are kept right</h2>
 *
 * <p>
 * Always through {@link Recognition#judge(Recognition.Match, List, int)}, the very feeding the album
 * answer uses, one photograph at a time:
 * </p>
 *
 * <ul>
 * <li><b>An album's faces changed</b> (found, decided, moved): its rows are replaced (row by row,
 * so a face nothing changed of keeps its id) and its photographs judged, in the same transaction as
 * its prototypes, on the request that changed them.</li>
 * <li><b>A prototype came or went</b> (a face confirmed, a confirmation taken back or changed, an
 * album with confirmed faces moved in or deleted): a face whose suggestion can change is one whose
 * cosine to that prototype reaches <code>threshold − margin</code> — below it, the prototype is
 * neither good enough to be suggested nor near enough to the face's best person to spoil the margin.
 * So one radius query of {@link FaceVectors} around the prototype — exact, every vector compared —
 * and every photograph it returns with an undecided face is judged again; for a prototype that went,
 * also every photograph matched as its person (from the table). Behind the request, on the store's
 * own thread. Nothing is missed, so nothing is healed later: within a photograph the rule only
 * shares out what the faces' similarities allow, and the photograph is judged whole.</li>
 * <li><b>The rule changed</b> — persons merged or separated, another threshold or margin, another
 * face model (the stamp {@value #RULES_KEY} in the meta table, which an index of the build before
 * does not have) — every photograph is judged again in the background, in batches, the old matches
 * answering meanwhile. A pass that finds nothing to change writes nothing.</li>
 * </ul>
 *
 * <h2>Threads</h2>
 *
 * <p>
 * The background work runs on a thread of the store's own, not on the space's low-priority
 * pipeline: that thread may be in the detection of a large album for minutes, and a name given is
 * to be felt across the library within seconds. It judges in batches, each read and judged outside
 * any lock — the photographs of a batch spread over half the processors, each judged by the very
 * same {@link Recognition.Match#assign}, so the result is the one of a single thread — and only its
 * changes written under {@link #lock()}, one transaction per batch. A batch one of whose albums a
 * request wrote meanwhile (judged with the prototypes of its moment) is judged again rather than
 * written, so a match is never written from rows or prototypes that are gone; a change of the
 * prototypes that touched no album of the batch is put right by its own radius query, which runs
 * after the batch on the same thread. A request writing an album waits for at most one such small
 * write; the lock is taken after the recognition's own and before the index's. A request never
 * touches Lucene either: the vectors of an album it wrote are fed from H2 on the store's thread,
 * before any radius query that thread asks next, and committed by it a little later; the thread is
 * never interrupted, since an interrupt closes the channel a Lucene file is written through.
 * </p>
 */
public final class FaceStore {

	private static final Logger LOG = Logger.getLogger(FaceStore.class.getName());

	/** The key of the stamp of the rule the matches were judged by, in the meta table. */
	public static final String RULES_KEY = "face_rules";

	/**
	 * The key of the work handed to the background and not done yet, in the meta table: a token
	 * written in the very transaction that writes a change of the prototypes (so that a kill leaves
	 * both or neither), {@value #DONE} once the background has done everything. A start that finds a
	 * token judges every photograph again: the work a stop or a kill lost is not known photograph by
	 * photograph.
	 */
	public static final String PENDING_KEY = "face_pending";

	/** The value of {@link #PENDING_KEY} when nothing is pending. */
	static final String DONE = "0";

	/** {@link #DONE}, for the tests. */
	public static final String DONE_FOR_TESTS = DONE;

	/**
	 * The key of the layout of the rows of the face store in the meta table: {@value #ROWS} for faces
	 * read together with their photographs (<code>face_photos</code>). Faces stored by a build before
	 * are read again, see {@link #upgrade()}.
	 */
	public static final String ROWS_KEY = "face_rows";

	/** The layout of the rows this build writes, see {@link #ROWS_KEY}. */
	static final String ROWS = "2";

	/**
	 * How long a reader of the matches waits at most for the background to judge what was handed to
	 * it, see {@link #awaitCurrent(long)}: the most the background took for one naming in the
	 * measurement of issue #341 (100 000 faces, the most frequent person) was some 600 ms.
	 */
	public static final long AWAIT_MILLIS = 2000;

	/** How long after a write of the vectors they are committed at the latest, in milliseconds. */
	static final long COMMIT_MILLIS = 2000;

	/**
	 * What the radius is widened by beyond <code>threshold − margin</code>: Lucene compares in
	 * single precision, the rule in double, and a face exactly on the edge must not fall out.
	 */
	static final double SLACK = 1e-4;

	/** How many rows a batch of the background reads, judges and writes at a time, roughly. */
	static final int BATCH_ROWS = 8192;

	/** How many photographs a batch of the background judges again at a time. */
	static final int BATCH_PHOTOGRAPHS = 4096;

	/** Below how many photographs a batch is judged on one thread. */
	static final int PARALLEL_FROM = 256;

	/** How many values an array parameter of one statement holds at most here. */
	private static final int CHUNK = 1024;

	/** The empty hash, never that of any album: what no album was read into. */
	private static final long NONE = 0;

	/** One face of an album as it is kept, see {@link FaceStore}. */
	public record Row(String name, int n, double x, double y, double w, double h, FaceState state, String person,
			String cluster, boolean detected, float[] embedding) {

		/** Whether the two describe the same face in every field. */
		boolean sameAs(Row other) {
			return name.equals(other.name) && n == other.n && x == other.x && y == other.y && w == other.w
				&& h == other.h && state == other.state && person.equals(other.person) && cluster.equals(other.cluster)
				&& detected == other.detected && Arrays.equals(embedding, other.embedding);
		}
	}

	/**
	 * A photograph the detector looked at, with or without a face, as the store holds it.
	 *
	 * @param name
	 *        Its file name.
	 * @param exif
	 *        The EXIF orientation it was described with, see issue #142; <code>0</code> where the
	 *        cache does not say.
	 */
	public record Photo(String name, int exif) {
		// A pair.
	}

	/**
	 * A face as the store holds it, for the album answer of slice 3 of issue #341.
	 *
	 * @param id
	 *        The id of its row, the key of its vector in {@link FaceVectors}.
	 * @param album
	 *        The path of its album, relative to the root of the space.
	 * @param face
	 *        The face.
	 * @param match
	 *        The person suggested for it, merges resolved; the empty string for nobody.
	 */
	public record StoredFace(long id, String album, Row face, String match) {
		// A tuple.
	}

	/** A photograph, by the path of its album (relative to the root of the space) and its name. */
	public record Photograph(String album, String name) {
		// A pair.
	}

	/**
	 * What the background did for the last name given or taken back, for the measurement.
	 *
	 * @param queries
	 *        How many radius queries were asked.
	 * @param found
	 *        How many faces they returned altogether.
	 * @param photographs
	 *        How many photographs were judged again.
	 * @param radiusMillis
	 *        How long the queries took.
	 * @param judgeMillis
	 *        How long the photographs took to be judged and written.
	 */
	public record Naming(int queries, int found, int photographs, long radiusMillis, long judgeMillis) {
		// A record.
	}

	/** The faces of one album as they are kept, read from the album's two sidecars and its decisions. */
	public static final class Album {

		private final List<Row> _rows;

		private final List<Photo> _photos;

		private final long _hash;

		private Album(List<Row> rows, List<Photo> photos) {
			_rows = rows;
			_photos = photos;
			_hash = hashOf(rows, photos);
		}

		/**
		 * The faces of the given album.
		 *
		 * <p>
		 * Its photographs are every photograph the album stores a decision about and every file the
		 * album's <code>.hashes.json</code> names whose contents the cache holds faces of: what the
		 * three files of the recognition's stamp say, whoever reads them. The faces of one photograph
		 * are numbered as the album answer numbers them ({@link FaceTags#answer}), a face called no
		 * face included.
		 * </p>
		 *
		 * @param album
		 *        The album's decisions, <code>null</code> for an album that stores none.
		 * @param cache
		 *        What the detector found, <code>null</code> for nothing.
		 * @param hashByName
		 *        Which contents each file of the album holds.
		 */
		public static Album of(AlbumInfo album, FaceCache cache, Map<String, String> hashByName) {
			Map<String, List<FaceTag>> tags = new HashMap<>();
			Set<String> names = new TreeSet<>();
			if (album != null) {
				for (ImagePart image : FaceIndex.imagesOf(album)) {
					if (!image.getTags().isEmpty()) {
						tags.put(image.getName(), image.getTags());
						names.add(image.getName());
					}
				}
			}
			if (cache != null && !cache.isEmpty()) {
				for (Map.Entry<String, String> entry : hashByName.entrySet()) {
					if (!cache.facesOf(entry.getValue()).isEmpty()) {
						names.add(entry.getKey());
					}
				}
			}
			List<Photo> photos = new ArrayList<>();
			if (cache != null && !cache.isEmpty()) {
				for (String name : new TreeSet<>(hashByName.keySet())) {
					String hash = hashByName.get(name);
					if (cache.knows(hash)) {
						Integer exif = cache.exifOf(hash);
						photos.add(new Photo(name, exif == null ? 0 : exif.intValue()));
					}
				}
			}
			List<Row> rows = new ArrayList<>();
			for (String name : names) {
				String hash = hashByName.get(name);
				List<FaceCache.Face> cached =
					cache == null || hash == null ? Collections.<FaceCache.Face> emptyList() : cache.facesOf(hash);
				List<FaceInfo> detected = new ArrayList<>(cached.size());
				for (int n = 0; n < cached.size(); n++) {
					FaceCache.Face face = cached.get(n);
					detected.add(FaceInfo.create().setIndex(n).setX(face.getX()).setY(face.getY()).setW(face.getW())
						.setH(face.getH()).setCluster(face.getCluster()));
				}
				FaceTags.Answer answer =
					FaceTags.answer(detected, tags.getOrDefault(name, Collections.<FaceTag> emptyList()), null);
				List<FaceInfo> faces = new ArrayList<>(answer.getFaces());
				faces.addAll(answer.getHidden());
				faces.sort(Comparator.comparingInt(FaceInfo::getIndex));
				for (FaceInfo face : faces) {
					int n = face.getIndex();
					boolean isDetection = n < answer.getDetections();
					rows.add(new Row(name, n, face.getX(), face.getY(), face.getW(), face.getH(), face.getState(),
						face.getPerson(), face.getCluster(), isDetection, isDetection ? cached.get(n).getEmbedding() : null));
				}
			}
			return new Album(rows, photos);
		}

		/** The faces, by photograph and number. */
		public List<Row> rows() {
			return _rows;
		}

		/** The photographs the detector looked at, by name. */
		public List<Photo> photos() {
			return _photos;
		}

		/** A hash of everything kept of the faces, never {@link FaceStore#NONE}. */
		public long hash() {
			return _hash;
		}

		/** Whether the album has no face at all. */
		public boolean isEmpty() {
			return _rows.isEmpty();
		}
	}

	/** What {@link #writeAlbum} hands over to {@link #albumWritten} once H2 committed. */
	static final class Written {

		/** Whether a number of the album's faces changed, or a face with numbers came or went. */
		boolean _vectors;
	}

	private final Path _root;

	private final SpaceIndex _index;

	private final Recognition _recognition;

	private final BooleanSupplier _active;

	/** What every write of the store takes, see {@link FaceStore}. */
	private final Object _lock = new Object();

	private volatile PeopleStore _people;

	// --- The background. ---

	private final Object _queue = new Object();

	private List<Recognition.Prototype> _came = new ArrayList<>();

	private List<Recognition.Prototype> _went = new ArrayList<>();

	/** The albums whose vectors are to be fed from H2, with whether their numbers changed, see {@link #refeed}. */
	private final Map<String, Boolean> _refeed = new LinkedHashMap<>();

	/** The albums whose vectors are to go, with whether the albums below them go too. */
	private final Map<String, Boolean> _removals = new LinkedHashMap<>();


	private boolean _check;

	private boolean _rules;

	private boolean _full;

	private boolean _scheduled;

	private ScheduledThreadPoolExecutor _worker;

	/** The commit of the vectors, scheduled after a write; <code>null</code> for none. */
	private ScheduledFuture<?> _commit;

	/** The threads a batch is judged on, see {@link FaceStore}; <code>null</code> before the first. */
	private java.util.concurrent.ExecutorService _judges;

	/** The tokens of {@link #PENDING_KEY}, unlike those of another process. */
	private final AtomicLong _tokens = new AtomicLong(System.nanoTime() & 0x7fffffffffffL);

	/** The last token written to {@link #PENDING_KEY} and not cleared, <code>null</code> for none; under {@link #_queue}. */
	private String _pendingToken;

	/** Whether the background works for a naming (or an album written), see {@link #awaitCurrent(long)}; under {@link #_queue}. */
	private boolean _working;

	/** Whether the background judges every photograph again, see {@link #awaitCurrent(long)}; under {@link #_queue}. */
	private boolean _fullRunning;

	/** Whether the background compares the rule, which may judge everything again; under {@link #_queue}. */
	private boolean _checkingRules;

	/** Whether the background is held, see {@link #hold(boolean)}; under {@link #_queue}. */
	private boolean _held;

	/** What runs at the start of every pass over every photograph, see {@link #onFullPass(Runnable)}. */
	private volatile Runnable _onFullPass;

	/** Counts every change of the matches, see {@link #version()}. */
	private final AtomicLong _matches = new AtomicLong();

	/** Counts every write of an album's rows, see {@link FaceStore}. */
	private final AtomicLong _epoch = new AtomicLong();

	/** The {@link #_epoch} of the last write of every album written, by its path. */
	private final Map<String, Long> _written = new java.util.concurrent.ConcurrentHashMap<>();

	/** The {@link #_epoch} of the last removal of albums. */
	private volatile long _removed;

	private volatile boolean _closed;

	// --- For the tests and the measurement. ---

	private final AtomicLong _judged = new AtomicLong();

	private final AtomicLong _writes = new AtomicLong();

	private final AtomicLong _fullPasses = new AtomicLong();

	private final AtomicLong _readNanos = new AtomicLong();

	private final AtomicLong _assignNanos = new AtomicLong();

	private final AtomicLong _writeNanos = new AtomicLong();

	private final AtomicLong _luceneNanos = new AtomicLong();

	private final AtomicLong _retries = new AtomicLong();

	private volatile Naming _lastNaming;

	/**
	 * Creates the face store of one space, kept in the given index.
	 *
	 * @param recognition
	 *        The recognition whose prototypes the faces are judged against, and whose reads fill
	 *        this store.
	 * @param active
	 *        Whether the space looks for faces at the moment.
	 */
	FaceStore(Path root, SpaceIndex index, Recognition recognition, BooleanSupplier active) {
		_root = root;
		_index = index;
		_recognition = recognition;
		_active = active;
	}

	/** Whether faces are kept at the moment: the space looks for faces. */
	public boolean isActive() {
		return !_closed && _active.getAsBoolean();
	}

	/** What every write of the store takes, see {@link FaceStore}. */
	Object lock() {
		return _lock;
	}

	/** The register a stored person id is resolved through, <code>null</code> for none. */
	PeopleStore people() {
		return _people;
	}

	/** Sets the register a stored person id is resolved through, and checks the rule against it. */
	public void setPeople(PeopleStore people) {
		_people = people;
		stampRules();
		peopleChanged();
	}

	/**
	 * Persons were merged (or the register changed otherwise): where the merges are not what the
	 * matches were judged with, every photograph is judged again, see {@link FaceStore}.
	 */
	public void peopleChanged() {
		if (!isActive()) {
			return;
		}
		synchronized (_queue) {
			_rules = true;
			schedule();
		}
	}

	/**
	 * What the recognition read the index into memory, or faces were switched on: albums of another
	 * face model lose their rows, and in the background the vectors are compared with H2 and the rule
	 * with the one the matches were judged by.
	 */
	void loaded() {
		if (!isActive()) {
			return;
		}
		String model = FaceDetection.MODEL;
		boolean[] other = { false };
		_index.read(connection -> {
			try (PreparedStatement select =
				connection.prepareStatement("SELECT COUNT(*) FROM face_albums WHERE model <> ? AND faces IS NOT NULL")) {
				select.setString(1, model);
				try (ResultSet rows = select.executeQuery()) {
					other[0] = rows.next() && rows.getLong(1) > 0;
				}
			}
			return null;
		}, null);
		if (other[0]) {
			synchronized (_lock) {
				write(connection -> {
					try (PreparedStatement delete = connection.prepareStatement(
						"DELETE FROM faces WHERE album IN (SELECT path FROM face_albums WHERE model <> ?)")) {
						delete.setString(1, model);
						delete.executeUpdate();
					}
					try (PreparedStatement update =
						connection.prepareStatement("UPDATE face_albums SET faces = NULL WHERE model <> ?")) {
						update.setString(1, model);
						update.executeUpdate();
					}
				});
				_matches.incrementAndGet();
			}
		}
		if (_people != null) {
			stampRules();
		}
		String pending = meta(PENDING_KEY);
		synchronized (_queue) {
			_check = true;
			_rules = true;
			if (!pending.isEmpty() && !pending.equals(DONE)) {
				// What a stop or a kill left undone: nobody knows which photographs it was about.
				_full = true;
				_pendingToken = pending;
			}
			schedule();
		}
	}

	/**
	 * Records the rule of the moment where the store holds no face yet, before the first one comes:
	 * everything that comes is judged by it. Left to the background, the first faces may be there
	 * before it looks, and everything is judged again for nothing, while no reader waits for a naming
	 * (issue #351).
	 */
	private void stampRules() {
		if (isActive() && !anyFace()) {
			storeRules(rules());
		}
	}

	/** A new token of work handed to the background, see {@link #PENDING_KEY}. */
	String newToken() {
		return Long.toString(_tokens.incrementAndGet());
	}

	/**
	 * Records the given token of work handed to the background in the given transaction: in the one
	 * that writes the change, so that a kill leaves both or neither, see {@link #PENDING_KEY}.
	 */
	static void writeToken(Connection connection, String token) throws SQLException {
		setMeta(connection, PENDING_KEY, token);
	}

	/** The value of the given key in the meta table, the empty string for none. */
	private String meta(String key) {
		return _index.read(connection -> {
			try (PreparedStatement select = connection.prepareStatement("SELECT val FROM meta WHERE name = ?")) {
				select.setString(1, key);
				try (ResultSet rows = select.executeQuery()) {
					return rows.next() ? rows.getString(1) : "";
				}
			}
		}, "");
	}

	private static void setMeta(Connection connection, String key, String value) throws SQLException {
		try (PreparedStatement merge = connection.prepareStatement("MERGE INTO meta (name, val) KEY (name) VALUES (?, ?)")) {
			merge.setString(1, key);
			merge.setString(2, value);
			merge.executeUpdate();
		}
	}

	// --- An album. ---

	/**
	 * Replaces the rows of the album at the given path by the given faces and judges its
	 * photographs, in the caller's transaction; under {@link #lock()}.
	 *
	 * @param match
	 *        The prototypes as they are now.
	 * @param out
	 *        Where the vectors to feed {@link FaceVectors} with are put, where any changed.
	 */
	void writeAlbum(Connection connection, String path, Album album, Recognition.Match match, Written out)
			throws SQLException {
		_written.put(path, Long.valueOf(_epoch.incrementAndGet()));
		List<Row> rows = album.rows();
		String[] matches = judgeRows(rows, match, _people);
		Map<String, StoredFace> before = new HashMap<>();
		try (PreparedStatement select = connection.prepareStatement("SELECT id, name, n, x, y, w, h, state, person, "
			+ "cluster, detected, embedding, match FROM faces WHERE album = ?")) {
			select.setString(1, path);
			try (ResultSet result = select.executeQuery()) {
				while (result.next()) {
					StoredFace face = stored(result, path);
					before.put(key(face.face().name(), face.face().n()), face);
				}
			}
		}
		boolean vectors = false;
		try (PreparedStatement insert = connection.prepareStatement("INSERT INTO faces (album, name, n, x, y, w, h, "
			+ "state, person, cluster, detected, embedding, match) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)");
				PreparedStatement update = connection.prepareStatement("UPDATE faces SET x = ?, y = ?, w = ?, h = ?, "
					+ "state = ?, person = ?, cluster = ?, detected = ?, embedding = ?, match = ? WHERE id = ?");
				PreparedStatement rematch = connection.prepareStatement("UPDATE faces SET match = ? WHERE id = ?");
				PreparedStatement delete = connection.prepareStatement("DELETE FROM faces WHERE id = ?")) {
			for (int n = 0; n < rows.size(); n++) {
				Row row = rows.get(n);
				StoredFace old = before.remove(key(row.name(), row.n()));
				if (old == null) {
					insert.setString(1, path);
					insert.setString(2, row.name());
					insert.setInt(3, row.n());
					insert.setDouble(4, row.x());
					insert.setDouble(5, row.y());
					insert.setDouble(6, row.w());
					insert.setDouble(7, row.h());
					insert.setInt(8, code(row.state()));
					insert.setString(9, row.person());
					insert.setString(10, row.cluster());
					insert.setBoolean(11, row.detected());
					insert.setBytes(12, row.embedding() == null ? null : Recognition.bytes(row.embedding()));
					insert.setString(13, matches[n]);
					insert.addBatch();
					vectors |= row.embedding() != null;
				} else if (!old.face().sameAs(row)) {
					update.setDouble(1, row.x());
					update.setDouble(2, row.y());
					update.setDouble(3, row.w());
					update.setDouble(4, row.h());
					update.setInt(5, code(row.state()));
					update.setString(6, row.person());
					update.setString(7, row.cluster());
					update.setBoolean(8, row.detected());
					update.setBytes(9, row.embedding() == null ? null : Recognition.bytes(row.embedding()));
					update.setString(10, matches[n]);
					update.setLong(11, old.id());
					update.addBatch();
					vectors |= old.face().detected() != row.detected()
						|| !Arrays.equals(old.face().embedding(), row.embedding());
				} else if (!old.match().equals(matches[n])) {
					rematch.setString(1, matches[n]);
					rematch.setLong(2, old.id());
					rematch.addBatch();
				}
			}
			for (StoredFace gone : before.values()) {
				delete.setLong(1, gone.id());
				delete.addBatch();
				vectors |= gone.face().embedding() != null;
			}
			delete.executeBatch();
			update.executeBatch();
			rematch.executeBatch();
			insert.executeBatch();
		}
		try (PreparedStatement delete = connection.prepareStatement("DELETE FROM face_photos WHERE album = ?")) {
			delete.setString(1, path);
			delete.executeUpdate();
		}
		try (PreparedStatement insert =
			connection.prepareStatement("INSERT INTO face_photos (album, name, exif) VALUES (?, ?, ?)")) {
			for (Photo photo : album.photos()) {
				insert.setString(1, path);
				insert.setString(2, photo.name());
				insert.setInt(3, photo.exif());
				insert.addBatch();
			}
			insert.executeBatch();
		}
		out._vectors = vectors;
		_writes.incrementAndGet();
	}

	/**
	 * Has {@link FaceVectors} fed with what {@link #writeAlbum} wrote, once H2 committed it, by the
	 * store's own thread: a request never waits for Lucene. The radius queries run on that thread
	 * too, after the feed, so none asks before the album's vectors are there.
	 */
	void albumWritten(String path, Written written) {
		_matches.incrementAndGet();
		synchronized (_queue) {
			_refeed.merge(path, Boolean.valueOf(written._vectors), Boolean::logicalOr);
			schedule();
		}
	}

	/**
	 * The albums at the given path (and below it, for a tree) went from H2, their rows with them;
	 * their vectors go too, on the store's own thread.
	 */
	void albumsRemoved(String path, boolean tree) {
		_removed = _epoch.incrementAndGet();
		_matches.incrementAndGet();
		if (!isActive()) {
			// A space that looks for no faces opens no vectors; the comparison with H2 drops what is
			// left once it does again.
			return;
		}
		synchronized (_queue) {
			_removals.merge(path, Boolean.valueOf(tree), Boolean::logicalOr);
			schedule();
		}
	}

	/**
	 * Commits the vectors on the store's own thread a little later, unless that is scheduled
	 * already: a request never waits for the disk.
	 */
	private void commitLater() {
		synchronized (_queue) {
			if (_closed || (_commit != null && !_commit.isDone())) {
				return;
			}
			try {
				_commit = worker().schedule(() -> {
					FaceVectors vectors = _index.faceVectors();
					if (vectors != null) {
						vectors.flush();
					}
				}, COMMIT_MILLIS, TimeUnit.MILLISECONDS);
			} catch (RejectedExecutionException ex) {
				_commit = null;
			}
		}
	}

	/**
	 * Prototypes came and went: the photographs whose matches they may change are judged again in
	 * the background, see {@link FaceStore}.
	 */
	void prototypesChanged(List<Recognition.Prototype> came, List<Recognition.Prototype> went, String token,
			boolean recorded) {
		if (!isActive() || token == null || (came.isEmpty() && went.isEmpty())) {
			return;
		}
		if (!recorded) {
			// Nothing of the index was written with the change (the album was not known to it): the
			// token on its own, before the work is handed over.
			write(connection -> writeToken(connection, token));
		}
		synchronized (_queue) {
			_pendingToken = token;
			_came.addAll(came);
			_went.addAll(went);
			schedule();
		}
	}

	// --- Judging. ---

	/**
	 * The match of every given row, judged photograph by photograph; the rows of one photograph
	 * stand together, by number.
	 */
	private String[] judgeRows(List<Row> rows, Recognition.Match match, PeopleStore people) {
		String[] result = new String[rows.size()];
		Arrays.fill(result, "");
		if (match == null || match.isEmpty()) {
			return result;
		}
		int start = 0;
		while (start < rows.size()) {
			int end = start + 1;
			while (end < rows.size() && rows.get(end).name().equals(rows.get(start).name())) {
				end++;
			}
			List<Recognition.Judged> faces = new ArrayList<>(end - start);
			for (int n = start; n < end; n++) {
				faces.add(judged(rows.get(n), people));
			}
			List<Recognition.Assignment> assignments = Recognition.judge(match, faces, 0);
			for (int n = start; n < end; n++) {
				Recognition.Assignment assignment = assignments.get(n - start);
				if (assignment != null) {
					result[n] = assignment.getPerson();
				}
			}
			_judged.incrementAndGet();
			start = end;
		}
		return result;
	}

	private static Recognition.Judged judged(Row row, PeopleStore people) {
		float[] embedding = row.detected() ? (row.embedding() == null ? new float[0] : row.embedding()) : null;
		return new Recognition.Judged(row.state(), FaceTags.person(row.person(), people), embedding);
	}

	/** A change of a match: the id of a row and its new match. */
	private record Rematch(long id, String match) {
		// A pair.
	}

	/** The rows of the given faces whose match differs from what they hold; the faces by album and photograph. */
	private List<Rematch> rematches(List<StoredFace> faces, Recognition.Match match, PeopleStore people) {
		List<Row> rows = new ArrayList<>(faces.size());
		for (StoredFace face : faces) {
			Row row = face.face();
			// The name alone tells the photographs apart here: make it unique across albums.
			rows.add(new Row(face.album() + "/" + row.name(), row.n(), 0, 0, 0, 0, row.state(), row.person(), "",
				row.detected(), row.embedding()));
		}
		String[] matches = judgeRows(rows, match, people);
		List<Rematch> result = new ArrayList<>();
		for (int n = 0; n < faces.size(); n++) {
			if (!faces.get(n).match().equals(matches[n])) {
				result.add(new Rematch(faces.get(n).id(), matches[n]));
			}
		}
		return result;
	}

	/** How many threads judge a batch: half the processors, the other half stay with the requests. */
	private static int judgeThreads() {
		return Math.max(1, Runtime.getRuntime().availableProcessors() / 2);
	}

	private java.util.concurrent.ExecutorService judges() {
		synchronized (_queue) {
			if (_judges == null) {
				_judges = java.util.concurrent.Executors.newFixedThreadPool(judgeThreads(), runnable -> {
					Thread thread = new Thread(runnable, "face-judge " + _root.getFileName());
					thread.setDaemon(true);
					thread.setPriority(Thread.MIN_PRIORITY);
					return thread;
				});
			}
			return _judges;
		}
	}

	/** Writes the given changes of matches, if any, as one transaction. */
	private void rematch(List<Rematch> changes) {
		if (changes.isEmpty()) {
			return;
		}
		write(connection -> {
			try (PreparedStatement update = connection.prepareStatement("UPDATE faces SET match = ? WHERE id = ?")) {
				for (Rematch change : changes) {
					update.setString(1, change.match());
					update.setLong(2, change.id());
					update.addBatch();
				}
				update.executeBatch();
			}
		});
		_matches.incrementAndGet();
	}

	/** Splits the given list into at most the given number of parts of about the same size, in order. */
	private static <T> List<List<T>> parts(List<T> all, int count) {
		List<List<T>> result = new ArrayList<>();
		int size = Math.max(1, (all.size() + count - 1) / count);
		for (int first = 0; first < all.size(); first += size) {
			result.add(all.subList(first, Math.min(all.size(), first + size)));
		}
		return result;
	}

	/** How many parts a batch of the given number of photographs is judged in, see {@link FaceStore}. */
	private static int partsOf(int photographs) {
		return Math.max(1, Math.min(judgeThreads(), photographs / PARALLEL_FROM));
	}

	/** Judges the given photographs again, in batches, each with a matcher of its moment. */
	private void judge(Collection<Photograph> photographs) {
		List<Photograph> all = new ArrayList<>(photographs);
		for (int first = 0; first < all.size() && !_closed; first += BATCH_PHOTOGRAPHS) {
			List<Photograph> chunk = all.subList(first, Math.min(all.size(), first + BATCH_PHOTOGRAPHS));
			List<SpaceIndex.Read<List<StoredFace>>> reads = new ArrayList<>();
			for (List<Photograph> part : parts(chunk, partsOf(chunk.size()))) {
				String[] albums = new String[part.size()];
				String[] names = new String[part.size()];
				for (int n = 0; n < part.size(); n++) {
					albums[n] = part.get(n).album();
					names[n] = part.get(n).name();
				}
				reads.add(connection -> {
					try (PreparedStatement select = connection.prepareStatement("SELECT f.id, f.album, f.name, f.n, "
						+ "f.x, f.y, f.w, f.h, f.state, f.person, f.cluster, f.detected, f.embedding, f.match "
						+ "FROM TABLE(a VARCHAR = ?, b VARCHAR = ?) t JOIN faces f ON f.album = t.a AND f.name = t.b "
						+ "ORDER BY f.album, f.name, f.n")) {
						select.setObject(1, albums);
						select.setObject(2, names);
						return storedFaces(select);
					}
				});
			}
			judgeBatch(reads);
		}
	}

	/** What one part of a batch read and judged. */
	private record Judgement(List<StoredFace> faces, List<Rematch> changes, long readNanos, long judgeNanos) {
		// A tuple.
	}

	/**
	 * Reads and judges the parts of a batch — each on a thread of its own, outside any lock, each
	 * photograph by one thread with the same matcher, so the result is that of a single thread — and
	 * writes the matches that changed under {@link #lock()}, as one transaction, see
	 * {@link FaceStore}.
	 *
	 * <p>
	 * Where an album of the batch was written (or albums removed) after the matcher was built, the
	 * batch is read and judged again instead of written: an album a request just wrote is never
	 * judged again here from rows or prototypes that are gone. A change of the prototypes alone is
	 * no reason: its own radius query runs after this batch.
	 * </p>
	 */
	private void judgeBatch(List<SpaceIndex.Read<List<StoredFace>>> reads) {
		while (!_closed) {
			long epoch = _epoch.get();
			PeopleStore people = _people;
			// Before any lock of the store: the recognition's own lock comes first, see FaceStore.
			Recognition.Match match = _recognition.matcher(people);
			List<Judgement> judgements = new ArrayList<>();
			if (reads.size() == 1) {
				judgements.add(judgement(reads.get(0), match, people));
			} else {
				List<Future<Judgement>> parts = new ArrayList<>();
				for (SpaceIndex.Read<List<StoredFace>> read : reads) {
					parts.add(judges().submit(() -> judgement(read, match, people)));
				}
				for (Future<Judgement> part : parts) {
					try {
						judgements.add(part.get());
					} catch (InterruptedException ex) {
						Thread.currentThread().interrupt();
						return;
					} catch (java.util.concurrent.ExecutionException ex) {
						throw new IllegalStateException("Cannot judge: " + ex.getCause(), ex.getCause());
					}
				}
			}
			List<Rematch> changes = new ArrayList<>();
			long readNanos = 0;
			long judgeNanos = 0;
			for (Judgement judgement : judgements) {
				changes.addAll(judgement.changes());
				readNanos = Math.max(readNanos, judgement.readNanos());
				judgeNanos = Math.max(judgeNanos, judgement.judgeNanos());
			}
			_readNanos.addAndGet(readNanos);
			_assignNanos.addAndGet(judgeNanos);
			long write = System.nanoTime();
			synchronized (_lock) {
				boolean overtaken = people != _people || _removed > epoch;
				for (int n = 0; n < judgements.size() && !overtaken; n++) {
					overtaken = overtaken(judgements.get(n).faces(), epoch);
				}
				if (overtaken) {
					_retries.incrementAndGet();
					continue;
				}
				rematch(changes);
			}
			_writeNanos.addAndGet(System.nanoTime() - write);
			return;
		}
	}

	/** Reads one part of a batch and judges it. */
	private Judgement judgement(SpaceIndex.Read<List<StoredFace>> read, Recognition.Match match, PeopleStore people) {
		long start = System.nanoTime();
		List<StoredFace> faces = _index.read(read, Collections.<StoredFace> emptyList());
		long loaded = System.nanoTime();
		List<Rematch> changes = rematches(faces, match, people);
		return new Judgement(faces, changes, loaded - start, System.nanoTime() - loaded);
	}

	/** Whether an album of the given faces was written after the given epoch. */
	private boolean overtaken(List<StoredFace> faces, long epoch) {
		String last = null;
		for (StoredFace face : faces) {
			if (face.album().equals(last)) {
				continue;
			}
			last = face.album();
			Long written = _written.get(last);
			if (written != null && written.longValue() > epoch) {
				return true;
			}
		}
		return false;
	}

	/**
	 * Holds the background before its next piece of work, or lets it go on; for the tests, which
	 * look at what a request committed before the background ran.
	 */
	public void hold(boolean held) {
		synchronized (_queue) {
			_held = held;
			_queue.notifyAll();
		}
	}

	/** Runs the given hook at the start of every pass over every photograph; for the tests. */
	public void onFullPass(Runnable hook) {
		_onFullPass = hook;
	}

	/** Judges every photograph again, in batches; writes only what changed. */
	private void judgeAll() {
		Runnable hook = _onFullPass;
		if (hook != null) {
			hook.run();
		}
		Map<String, Long> counts = _index.read(connection -> {
			Map<String, Long> result = new LinkedHashMap<>();
			try (Statement statement = connection.createStatement();
					ResultSet rows = statement.executeQuery("SELECT album, COUNT(*) FROM faces GROUP BY album ORDER BY album")) {
				while (rows.next()) {
					result.put(rows.getString(1), Long.valueOf(rows.getLong(2)));
				}
			}
			return result;
		}, Collections.<String, Long> emptyMap());
		List<String> batch = new ArrayList<>();
		long size = 0;
		for (Iterator<Map.Entry<String, Long>> it = counts.entrySet().iterator(); it.hasNext() && !_closed;) {
			Map.Entry<String, Long> entry = it.next();
			batch.add(entry.getKey());
			size += entry.getValue().longValue();
			if (size >= BATCH_ROWS || !it.hasNext()) {
				judgeAlbums(batch, (int) size);
				batch.clear();
				size = 0;
			}
		}
		_fullPasses.incrementAndGet();
	}

	/** Judges every photograph of the given albums again, of about the given number of faces. */
	private void judgeAlbums(List<String> albums, int faces) {
		List<SpaceIndex.Read<List<StoredFace>>> reads = new ArrayList<>();
		// About two and a half faces a photograph.
		for (List<String> part : parts(albums, Math.min(albums.size(), partsOf(faces * 2 / 5)))) {
			String[] paths = part.toArray(new String[part.size()]);
			reads.add(connection -> {
				try (PreparedStatement select = connection.prepareStatement("SELECT f.id, f.album, f.name, f.n, f.x, "
					+ "f.y, f.w, f.h, f.state, f.person, f.cluster, f.detected, f.embedding, f.match "
					+ "FROM TABLE(a VARCHAR = ?) t JOIN faces f ON f.album = t.a ORDER BY f.album, f.name, f.n")) {
					select.setObject(1, paths);
					return storedFaces(select);
				}
			});
		}
		judgeBatch(reads);
	}

	/**
	 * Judges again what the given prototypes may have changed: one radius query around each, the
	 * photographs of the undecided faces it finds, and the photographs matched as the person of a
	 * prototype that went.
	 */
	private void naming(List<Recognition.Prototype> came, List<Recognition.Prototype> went) {
		List<Recognition.Prototype> added = new ArrayList<>(came);
		List<Recognition.Prototype> removed = new ArrayList<>(went);
		// An album moved: the same prototypes went and came, nothing to do.
		for (Iterator<Recognition.Prototype> it = added.iterator(); it.hasNext();) {
			Recognition.Prototype prototype = it.next();
			for (int n = 0; n < removed.size(); n++) {
				if (removed.get(n).sameAs(prototype)) {
					removed.remove(n);
					it.remove();
					break;
				}
			}
		}
		if (added.isEmpty() && removed.isEmpty()) {
			return;
		}
		long start = System.nanoTime();
		List<float[]> vectors = new ArrayList<>();
		for (List<Recognition.Prototype> list : List.of(added, removed)) {
			for (Recognition.Prototype prototype : list) {
				float[] vector = prototype.getEmbedding();
				if (vector.length > 0 && vectors.stream().noneMatch(known -> Arrays.equals(known, vector))) {
					vectors.add(vector);
				}
			}
		}
		FaceVectors index = _index.faceVectors();
		float radius = (float) (Recognition.threshold() - Recognition.margin() - SLACK);
		Set<Long> ids = new java.util.HashSet<>();
		int found = 0;
		if (index != null) {
			for (float[] vector : vectors) {
				try {
					long[] near = index.within(vector, radius);
					found += near.length;
					for (long id : near) {
						ids.add(Long.valueOf(id));
					}
				} catch (IOException | RuntimeException ex) {
					LOG.log(Level.WARNING, "Cannot ask the face vectors: " + ex.getMessage(), ex);
				}
			}
		}
		long radiusDone = System.nanoTime();
		Set<Photograph> photographs = new LinkedHashSet<>(openPhotographs(ids));
		PeopleStore people = _people;
		Set<String> persons = new LinkedHashSet<>();
		for (Recognition.Prototype prototype : removed) {
			persons.add(FaceTags.person(prototype.getPerson(), people));
		}
		if (!persons.isEmpty()) {
			photographs.addAll(matched(persons));
		}
		judge(photographs);
		_lastNaming = new Naming(vectors.size(), found, photographs.size(), (radiusDone - start) / 1_000_000,
			(System.nanoTime() - radiusDone) / 1_000_000);
	}

	/** The photographs of the given rows that are undecided faces with numbers. */
	private List<Photograph> openPhotographs(Set<Long> ids) {
		if (ids.isEmpty()) {
			return Collections.emptyList();
		}
		Long[] all = ids.toArray(new Long[ids.size()]);
		return _index.read(connection -> {
			Set<Photograph> result = new LinkedHashSet<>();
			try (PreparedStatement select = connection.prepareStatement("SELECT DISTINCT f.album, f.name "
				+ "FROM TABLE(x BIGINT = ?) t JOIN faces f ON f.id = t.x WHERE f.state = ? AND f.person = '' AND f.detected")) {
				for (int first = 0; first < all.length; first += CHUNK) {
					select.setObject(1, Arrays.copyOfRange(all, first, Math.min(all.length, first + CHUNK)));
					select.setInt(2, code(FaceState.UNDECIDED));
					try (ResultSet rows = select.executeQuery()) {
						while (rows.next()) {
							result.add(new Photograph(rows.getString(1), rows.getString(2)));
						}
					}
				}
			}
			return new ArrayList<>(result);
		}, Collections.<Photograph> emptyList());
	}

	// --- Keeping the vectors in step with H2. ---

	/**
	 * Compares the markers of {@link FaceVectors} with the hashes H2 holds, and feeds again from H2
	 * every album whose marker differs; drops what H2 does not hold. A folder of another face model
	 * is emptied first.
	 */
	private void checkVectors() {
		FaceVectors vectors = _index.faceVectors();
		if (vectors == null) {
			return;
		}
		if (!FaceDetection.MODEL.equals(vectors.stamp())) {
			vectors.reset(FaceDetection.MODEL);
		}
		Map<String, Long> hashes = hashes();
		Map<String, Long> markers;
		try {
			markers = vectors.markers();
		} catch (IOException ex) {
			LOG.log(Level.WARNING, "Cannot read the face vectors: " + ex.getMessage(), ex);
			return;
		}
		for (String path : markers.keySet()) {
			if (!hashes.containsKey(path)) {
				// Read again from H2 there: a request may have written the album since.
				refeed(path, true);
			}
		}
		for (Map.Entry<String, Long> entry : hashes.entrySet()) {
			if (!entry.getValue().equals(markers.get(entry.getKey()))) {
				refeed(entry.getKey(), true);
			}
		}
	}

	/** The hash of every album whose faces H2 holds, by its path. */
	private Map<String, Long> hashes() {
		return _index.read(connection -> {
			Map<String, Long> result = new HashMap<>();
			try (Statement statement = connection.createStatement();
					ResultSet rows = statement.executeQuery("SELECT path, faces FROM face_albums WHERE faces IS NOT NULL")) {
				while (rows.next()) {
					result.put(rows.getString(1), Long.valueOf(rows.getLong(2)));
				}
			}
			return result;
		}, Collections.<String, Long> emptyMap());
	}

	/**
	 * Feeds the vectors of the album at the given path from H2, where its marker differs from the
	 * hash H2 holds; drops them where H2 holds no faces of it.
	 *
	 * <p>
	 * Without the store's lock: an album a request writes meanwhile has its own feed queued behind
	 * this one, which puts right whatever this one read before the write.
	 * </p>
	 *
	 * @param changed
	 *        Whether the numbers of the album changed; where they did not, the marker alone is set,
	 *        unless the album has none: its vectors went with it (an album that counted as not read
	 *        for a while), and a marker without them would hide that for good, see issue #351.
	 */
	private void refeed(String path, boolean changed) {
		FaceVectors vectors = _index.faceVectors();
		if (vectors == null) {
			return;
		}
		boolean numbers = changed || vectors.marker(path) == NONE;
		Object[] read = _index.read(connection -> {
			long hash = NONE;
			try (PreparedStatement select =
				connection.prepareStatement("SELECT faces FROM face_albums WHERE path = ? AND faces IS NOT NULL")) {
				select.setString(1, path);
				try (ResultSet rows = select.executeQuery()) {
					if (rows.next()) {
						hash = rows.getLong(1);
					}
				}
			}
			List<FaceVectors.Entry> entries = new ArrayList<>();
			if (numbers && hash != NONE) {
				try (PreparedStatement select = connection
					.prepareStatement("SELECT id, embedding FROM faces WHERE album = ? AND embedding IS NOT NULL")) {
					select.setString(1, path);
					try (ResultSet rows = select.executeQuery()) {
						while (rows.next()) {
							entries.add(new FaceVectors.Entry(rows.getLong(1), Recognition.floats(rows.getBytes(2))));
						}
					}
				}
			}
			return new Object[] { Long.valueOf(hash), entries };
		}, null);
		if (read == null) {
			return;
		}
		long hash = ((Long) read[0]).longValue();
		@SuppressWarnings("unchecked")
		List<FaceVectors.Entry> entries = (List<FaceVectors.Entry>) read[1];
		long start = System.nanoTime();
		try {
			if (hash == NONE) {
				vectors.removeAlbum(path);
			} else if (vectors.marker(path) != hash) {
				if (numbers) {
					vectors.write(path, hash, entries);
				} else {
					vectors.mark(path, hash);
				}
			}
			commitLater();
		} catch (IOException | RuntimeException ex) {
			LOG.log(Level.WARNING, "Cannot write the face vectors of '" + path + "': " + ex.getMessage(), ex);
		}
		_luceneNanos.addAndGet(System.nanoTime() - start);
	}

	/** Drops the vectors of the album at the given path, and of the albums below it for a tree. */
	private void remove(String path, boolean tree) {
		FaceVectors vectors = _index.faceVectors();
		if (vectors == null) {
			return;
		}
		if (tree) {
			vectors.removeTree(path);
		} else {
			vectors.removeAlbum(path);
		}
		commitLater();
	}

	// --- The rule. ---

	/**
	 * What the matches depend on besides the prototypes: the face model, the threshold, the margin
	 * and the merges of the register.
	 */
	String rules() {
		StringBuilder merges = new StringBuilder();
		PeopleStore people = _people;
		if (people != null) {
			List<String> pairs = new ArrayList<>();
			for (PeopleStore.Entry entry : people.getPeople()) {
				for (String alias : entry.getAliases()) {
					pairs.add(alias + ">" + entry.getId());
				}
			}
			Collections.sort(pairs);
			for (String pair : pairs) {
				merges.append(pair).append(',');
			}
		}
		return FaceDetection.MODEL + "|" + Recognition.threshold() + "|" + Recognition.margin() + "|"
			+ Long.toHexString(hashOf(merges.toString()));
	}

	/** Whether the store holds any face at all. */
	private boolean anyFace() {
		return _index.read(connection -> {
			try (Statement statement = connection.createStatement();
					ResultSet rows = statement.executeQuery("SELECT 1 FROM faces LIMIT 1")) {
				return Boolean.valueOf(rows.next());
			}
		}, Boolean.TRUE).booleanValue();
	}

	private String storedRules() {
		return _index.read(connection -> {
			try (PreparedStatement select = connection.prepareStatement("SELECT val FROM meta WHERE name = ?")) {
				select.setString(1, RULES_KEY);
				try (ResultSet rows = select.executeQuery()) {
					return rows.next() ? rows.getString(1) : "";
				}
			}
		}, "");
	}

	private void storeRules(String rules) {
		if (rules.equals(storedRules())) {
			return;
		}
		write(connection -> {
			try (PreparedStatement merge =
				connection.prepareStatement("MERGE INTO meta (name, val) KEY (name) VALUES (?, ?)")) {
				merge.setString(1, RULES_KEY);
				merge.setString(2, rules);
				merge.executeUpdate();
			}
		});
	}

	// --- The background. ---

	/** Starts the drain of what is pending, unless it runs; under {@link #_queue}. */
	private void schedule() {
		if (_scheduled || _closed) {
			return;
		}
		_scheduled = true;
		try {
			worker().execute(this::drain);
		} catch (RejectedExecutionException ex) {
			_scheduled = false;
		}
	}

	private ScheduledThreadPoolExecutor worker() {
		synchronized (_queue) {
			if (_worker == null) {
				_worker = new ScheduledThreadPoolExecutor(1, runnable -> {
					Thread thread = new Thread(runnable, "face-store " + _root.getFileName());
					thread.setDaemon(true);
					thread.setPriority(Thread.MIN_PRIORITY);
					return thread;
				});
				_worker.setExecuteExistingDelayedTasksAfterShutdownPolicy(false);
			}
			return _worker;
		}
	}

	/** Does what is pending until nothing is, see {@link FaceStore}. */
	private void drain() {
		for (;;) {
			synchronized (_queue) {
				while (_held && !_closed) {
					try {
						_queue.wait();
					} catch (InterruptedException ex) {
						Thread.currentThread().interrupt();
						return;
					}
				}
			}
			boolean check;
			boolean rules;
			boolean full;
			List<Recognition.Prototype> came;
			List<Recognition.Prototype> went;
			Map<String, Boolean> refeed;
			Map<String, Boolean> removals;
			String cleared = null;
			synchronized (_queue) {
				check = _check;
				rules = _rules;
				full = _full;
				came = _came;
				went = _went;
				refeed = new LinkedHashMap<>(_refeed);
				removals = new LinkedHashMap<>(_removals);
				_removals.clear();
				_check = false;
				_rules = false;
				_full = false;
				_came = new ArrayList<>();
				_went = new ArrayList<>();
				_refeed.clear();
				// What a reader waits for, see awaitCurrent(long): the work of a naming, never a pass
				// over everything.
				_fullRunning = full;
				_checkingRules = rules;
				_working = !full && (!came.isEmpty() || !went.isEmpty() || !refeed.isEmpty() || !removals.isEmpty());
				if (full) {
					_queue.notifyAll();
				}
				if (_closed || (!check && !rules && !full && came.isEmpty() && went.isEmpty() && refeed.isEmpty()
					&& removals.isEmpty())) {
					if (_pendingToken != null && !_closed) {
						cleared = _pendingToken;
					} else {
						_scheduled = false;
						// Whoever waits for the matches to be current, see awaitCurrent(long).
						_queue.notifyAll();
						return;
					}
				}
			}
			if (cleared != null) {
				// Everything is done: the token goes, unless a newer one came meanwhile.
				String token = cleared;
				write(connection -> {
					try (PreparedStatement update =
						connection.prepareStatement("UPDATE meta SET val = ? WHERE name = ? AND val = ?")) {
						update.setString(1, DONE);
						update.setString(2, PENDING_KEY);
						update.setString(3, token);
						update.executeUpdate();
					}
				});
				synchronized (_queue) {
					if (token.equals(_pendingToken)) {
						_pendingToken = null;
					}
				}
				continue;
			}
			try {
				if (check) {
					checkVectors();
				}
				// The removals first: a feed reads H2, which knows whether the album is there again.
				for (Map.Entry<String, Boolean> removal : removals.entrySet()) {
					remove(removal.getKey(), removal.getValue().booleanValue());
				}
				for (Map.Entry<String, Boolean> feed : refeed.entrySet()) {
					refeed(feed.getKey(), feed.getValue().booleanValue());
				}
				String current = null;
				if (rules) {
					current = rules();
					String stored = storedRules();
					if (!current.equals(stored)) {
						if (!anyFace()) {
							// Nothing judged by another rule, what comes is judged by this one.
							storeRules(current);
						} else {
							full = true;
						}
					}
				}
				synchronized (_queue) {
					_checkingRules = false;
					if (full) {
						_fullRunning = true;
						_working = false;
						_queue.notifyAll();
					}
				}
				if (full) {
					// Every photograph with the prototypes of the moment: what came and went is in it.
					judgeAll();
					storeRules(current != null ? current : rules());
				} else if (!came.isEmpty() || !went.isEmpty()) {
					naming(came, went);
				}
			} catch (RuntimeException ex) {
				LOG.log(Level.WARNING, "The face store of '" + _root + "' failed: " + ex.getMessage(), ex);
			} finally {
				synchronized (_queue) {
					_fullRunning = false;
					_checkingRules = false;
					_working = false;
					_queue.notifyAll();
				}
			}
		}
	}

	/**
	 * A number that changes after every committed change of the matches (an album written or
	 * removed, a batch of matches judged again): what was computed from them stays true while it does
	 * not change. Only compared for equality, within this process.
	 */
	public long version() {
		return _matches.get();
	}

	/**
	 * Waits until the background has put right everything handed to it so far, at most the given
	 * time: what the search does before it asks for the photographs of a person, so that a search
	 * issued after a naming returned finds what the naming changed (issue #341).
	 *
	 * <p>
	 * Waits for nothing where nothing is pending, and never inside a lock of the store. Never for a
	 * pass over every photograph (a change of the rule, work a stop left undone): while it runs, or is
	 * about to, the old matches answer, as decided for issue #341 — it takes seconds on a large
	 * library. Beyond the given time the matches of the moment answer as well: the photographs the
	 * background has not judged yet are found as before the change, and the next search finds them.
	 * </p>
	 *
	 * @return Whether nothing is pending any more: <code>false</code> where the time was up, and where
	 *         a naming is still to be judged behind a pass over everything.
	 */
	public boolean awaitCurrent(long millis) {
		long end = System.currentTimeMillis() + millis;
		synchronized (_queue) {
			while (!_closed && !_full && !_fullRunning && changesPending()) {
				long remaining = end - System.currentTimeMillis();
				if (remaining <= 0) {
					return false;
				}
				try {
					_queue.wait(remaining);
				} catch (InterruptedException ex) {
					Thread.currentThread().interrupt();
					return false;
				}
			}
			return !changesPending();
		}
	}

	/** Whether the work of a naming, or of an album written or gone, is not done yet; under {@link #_queue}. */
	private boolean changesPending() {
		return _working || !_came.isEmpty() || !_went.isEmpty() || !_refeed.isEmpty() || !_removals.isEmpty();
	}

	/**
	 * Whether every photograph is to be judged again, or is being judged again (a change of the rule,
	 * work a stop left undone), so that the matches may be stale anywhere: the album answer judges
	 * an album itself meanwhile, see {@link FaceIndex}.
	 */
	public boolean judgingAll() {
		synchronized (_queue) {
			return _full || _fullRunning || _rules || _checkingRules;
		}
	}

	/** Waits until the background has done everything pending; for the tests and the measurement. */
	public void settle() throws InterruptedException {
		for (;;) {
			Future<?> done;
			synchronized (_queue) {
				if (_closed) {
					return;
				}
				done = worker().submit(() -> {
					// Nothing; being run at all is the answer.
				});
			}
			try {
				done.get();
			} catch (java.util.concurrent.ExecutionException ex) {
				return;
			}
			synchronized (_queue) {
				if (!_scheduled && !_check && !_rules && !_full && _came.isEmpty() && _went.isEmpty()
					&& _refeed.isEmpty() && _removals.isEmpty()) {
					return;
				}
			}
		}
	}

	/**
	 * Judges every photograph again in the background, as a change of the rule does, without waiting
	 * for it; for the tests and the measurement.
	 */
	public void judgeAllLater() {
		synchronized (_queue) {
			_full = true;
			schedule();
		}
	}

	/** Stops the background; what is pending is done by the next start. */
	public void close() {
		ScheduledThreadPoolExecutor worker;
		java.util.concurrent.ExecutorService judges;
		synchronized (_queue) {
			_closed = true;
			_queue.notifyAll();
			worker = _worker;
			_worker = null;
			judges = _judges;
			_judges = null;
		}
		if (judges != null) {
			judges.shutdownNow();
		}
		if (worker != null) {
			// Never interrupted: the thread writes Lucene's files, and an interrupt closes the channel
			// a file is written through. What runs sees the store closed and ends at its next batch.
			worker.shutdown();
			try {
				worker.awaitTermination(10, TimeUnit.SECONDS);
			} catch (InterruptedException ex) {
				Thread.currentThread().interrupt();
			}
		}
	}

	/** How many batches were judged again because an album write overtook them; for the measurement. */
	public long retries() {
		return _retries.get();
	}

	/** How many photographs were judged since this store was created. */
	public long judged() {
		return _judged.get();
	}

	/** How many transactions this store wrote since it was created (an album, a batch of matches). */
	public long writes() {
		return _writes.get();
	}

	/** How many passes over every photograph ran since this store was created. */
	public long fullPasses() {
		return _fullPasses.get();
	}

	/**
	 * How long the background spent since this store was created reading the rows of the
	 * photographs it judged, judging them, and writing what changed, and how long the albums written
	 * took in {@link FaceVectors}, in milliseconds; for the measurement.
	 */
	public long[] timings() {
		return new long[] { _readNanos.get() / 1_000_000, _assignNanos.get() / 1_000_000, _writeNanos.get() / 1_000_000,
			_luceneNanos.get() / 1_000_000 };
	}

	/** What the last name given or taken back cost the background, <code>null</code> before any. */
	public Naming lastNaming() {
		return _lastNaming;
	}

	// --- Reading, for the search and the album answer (slices 2 and 3 of issue #341). ---

	/**
	 * Every photograph a face of which is matched as one of the given persons.
	 *
	 * @param persons
	 *        Person ids as the matches hold them, merges resolved: a survivor's id (the caller adds
	 *        its aliases where a match of before a merge is to count, until the re-judge is through).
	 * @return The photographs, by album and name, sorted.
	 */
	public List<Photograph> matched(Collection<String> persons) {
		if (persons.isEmpty()) {
			return Collections.emptyList();
		}
		String[] ids = persons.toArray(new String[persons.size()]);
		return _index.read(connection -> {
			List<Photograph> result = new ArrayList<>();
			try (PreparedStatement select = connection.prepareStatement("SELECT DISTINCT f.album, f.name "
				+ "FROM TABLE(x VARCHAR = ?) t JOIN faces f ON f.match = t.x ORDER BY f.album, f.name")) {
				select.setObject(1, ids);
				try (ResultSet rows = select.executeQuery()) {
					while (rows.next()) {
						result.add(new Photograph(rows.getString(1), rows.getString(2)));
					}
				}
			}
			return result;
		}, Collections.<Photograph> emptyList());
	}

	/**
	 * The ids of the rows of the search (<code>photos.id</code>) of every photograph a face of which
	 * is matched as one of the given persons, ascending: the paths of <code>face_albums</code> and of
	 * the search's <code>albums</code> are spelled alike (relative to the root, with <code>/</code>).
	 * A photograph the search does not know (yet) is not in it.
	 */
	public long[] matchedPhotoIds(Collection<String> persons) {
		if (persons.isEmpty()) {
			return new long[0];
		}
		String[] ids = persons.toArray(new String[persons.size()]);
		return _index.read(connection -> {
			List<Long> result = new ArrayList<>();
			try (PreparedStatement select = connection.prepareStatement("SELECT DISTINCT p.id FROM TABLE(x VARCHAR = ?) t "
				+ "JOIN faces f ON f.match = t.x JOIN albums a ON a.path = f.album "
				+ "JOIN photos p ON p.album = a.id AND p.name = f.name ORDER BY p.id")) {
				select.setObject(1, ids);
				try (ResultSet rows = select.executeQuery()) {
					while (rows.next()) {
						result.add(Long.valueOf(rows.getLong(1)));
					}
				}
			}
			long[] array = new long[result.size()];
			for (int n = 0; n < array.length; n++) {
				array[n] = result.get(n).longValue();
			}
			return array;
		}, new long[0]);
	}

	/**
	 * The persons a face of which is matched in the albums at or below the given path.
	 *
	 * <p>
	 * The albums below a path are a range of the index on the album, see {@link #below(String)}: no
	 * <code>LIKE</code>, which H2 answers by reading every row of the table.
	 * </p>
	 *
	 * @param scope
	 *        The path of an album relative to the root, the empty string for the whole space.
	 */
	public Set<String> personsMatched(String scope) {
		return _index.read(connection -> {
			Set<String> result = new TreeSet<>();
			if (scope.isEmpty()) {
				try (Statement statement = connection.createStatement();
						ResultSet rows = statement.executeQuery("SELECT DISTINCT match FROM faces WHERE match <> ''")) {
					while (rows.next()) {
						result.add(rows.getString(1));
					}
				}
				return result;
			}
			String[] range = below(scope);
			for (String sql : new String[] { "SELECT DISTINCT match FROM faces WHERE album = ? AND match <> ''",
				"SELECT DISTINCT match FROM faces WHERE album >= ? AND album < ? AND match <> ''" }) {
				try (PreparedStatement select = connection.prepareStatement(sql)) {
					if (sql.contains(">=")) {
						select.setString(1, range[0]);
						select.setString(2, range[1]);
					} else {
						select.setString(1, scope);
					}
					try (ResultSet rows = select.executeQuery()) {
						while (rows.next()) {
							result.add(rows.getString(1));
						}
					}
				}
			}
			return result;
		}, Collections.<String> emptySet());
	}

	/**
	 * The range of the paths of the albums below the given one: from the path and a slash, up to and
	 * not including the path and the character after the slash. Every path below sorts within it,
	 * and nothing else: a sibling "a b" or "a-b" sorts before "a/", and "a0" is the end.
	 */
	static String[] below(String path) {
		return new String[] { path + "/", path + (char) ('/' + 1) };
	}

	/**
	 * The faces of the album at the given path, with their boxes (the raw raster), decisions,
	 * matches and numbers, by photograph and number.
	 */
	public List<StoredFace> facesOf(String album) {
		return facesOf(album, true);
	}

	/**
	 * {@link #facesOf(String)}, without their numbers where <code>numbers</code> is not set (the
	 * {@link Row#embedding()} then <code>null</code> for every face): what an album answer reads that
	 * judges nothing.
	 */
	public List<StoredFace> facesOf(String album, boolean numbers) {
		return _index.read(connection -> {
			try (PreparedStatement select = connection.prepareStatement("SELECT id, album, name, n, x, y, w, h, state, "
				+ "person, cluster, detected, " + (numbers ? "embedding" : "NULL") + ", match FROM faces WHERE album = ? "
				+ "ORDER BY name, n")) {
				select.setString(1, album);
				return storedFaces(select);
			}
		}, Collections.<StoredFace> emptyList());
	}

	/**
	 * The photographs of the album at the given path the detector looked at, with or without a
	 * face, each with the EXIF orientation it was described with ({@link Photo#exif()}), by name.
	 */
	public Map<String, Integer> photosOf(String album) {
		return _index.read(connection -> {
			Map<String, Integer> result = new HashMap<>();
			try (PreparedStatement select = connection.prepareStatement("SELECT name, exif FROM face_photos WHERE album = ?")) {
				select.setString(1, album);
				try (ResultSet rows = select.executeQuery()) {
					while (rows.next()) {
						result.put(rows.getString(1), Integer.valueOf(rows.getInt(2)));
					}
				}
			}
			return result;
		}, Collections.<String, Integer> emptyMap());
	}

	/**
	 * Puts right an index whose faces were stored in a layout before this build's
	 * ({@link #ROWS_KEY}): every album counts as not read, in one transaction with the new layout's
	 * stamp, so that the walk reads each again once and a kill leaves either. What the recognition
	 * does before it reads the index.
	 */
	void upgrade() {
		if (ROWS.equals(meta(ROWS_KEY))) {
			return;
		}
		boolean stored = _index.read(connection -> {
			try (Statement statement = connection.createStatement();
					ResultSet rows = statement.executeQuery("SELECT COUNT(*) FROM face_albums WHERE faces IS NOT NULL")) {
				return Boolean.valueOf(rows.next() && rows.getLong(1) > 0);
			}
		}, Boolean.FALSE).booleanValue();
		if (!stored && !isActive()) {
			// Nothing to put right, and a space that looks for no faces writes nothing.
			return;
		}
		write(connection -> {
			if (stored) {
				try (Statement statement = connection.createStatement()) {
					statement.executeUpdate("UPDATE face_albums SET faces = NULL");
				}
			}
			setMeta(connection, ROWS_KEY, ROWS);
		});
	}

	// --- Helpers. ---

	private static List<StoredFace> storedFaces(PreparedStatement select) throws SQLException {
		List<StoredFace> result = new ArrayList<>();
		try (ResultSet rows = select.executeQuery()) {
			while (rows.next()) {
				result.add(new StoredFace(rows.getLong(1), rows.getString(2), new Row(rows.getString(3), rows.getInt(4),
					rows.getDouble(5), rows.getDouble(6), rows.getDouble(7), rows.getDouble(8), state(rows.getInt(9)),
					rows.getString(10), rows.getString(11), rows.getBoolean(12), embedding(rows.getBytes(13))),
					rows.getString(14)));
			}
		}
		return result;
	}

	/** A row of <code>SELECT id, name, n, x, y, w, h, state, person, cluster, detected, embedding, match</code>. */
	private static StoredFace stored(ResultSet rows, String album) throws SQLException {
		return new StoredFace(rows.getLong(1), album,
			new Row(rows.getString(2), rows.getInt(3), rows.getDouble(4), rows.getDouble(5), rows.getDouble(6),
				rows.getDouble(7), state(rows.getInt(8)), rows.getString(9), rows.getString(10), rows.getBoolean(11),
				embedding(rows.getBytes(12))),
			rows.getString(13));
	}

	private static float[] embedding(byte[] bytes) {
		return bytes == null ? null : Recognition.floats(bytes);
	}

	private static String key(String name, int n) {
		return n + "/" + name;
	}

	/** How a state is stored, see {@link SpaceIndex}. */
	static int code(FaceState state) {
		switch (state) {
			case CONFIRMED:
				return 1;
			case REJECTED:
				return 2;
			case NOT_A_FACE:
				return 3;
			case UNDECIDED:
			default:
				return 0;
		}
	}

	/** The state stored as the given code, see {@link #code(FaceState)}. */
	static FaceState state(int code) {
		switch (code) {
			case 1:
				return FaceState.CONFIRMED;
			case 2:
				return FaceState.REJECTED;
			case 3:
				return FaceState.NOT_A_FACE;
			default:
				return FaceState.UNDECIDED;
		}
	}

	private void write(SpaceIndex.Write write) {
		if (_index.write(write)) {
			_writes.incrementAndGet();
		}
	}

	/** A hash of the given rows and photographs, see {@link Album#hash()}. */
	static long hashOf(List<Row> rows, List<Photo> photos) {
		MessageDigest digest = sha256();
		ByteBuffer number = ByteBuffer.allocate(8);
		for (Photo photo : photos) {
			digest.update(photo.name().getBytes(StandardCharsets.UTF_8));
			digest.update((byte) 0);
			update(digest, number, photo.exif());
		}
		digest.update((byte) 1);
		for (Row row : rows) {
			digest.update(row.name().getBytes(StandardCharsets.UTF_8));
			digest.update((byte) 0);
			update(digest, number, row.n());
			update(digest, number, Double.doubleToLongBits(row.x()));
			update(digest, number, Double.doubleToLongBits(row.y()));
			update(digest, number, Double.doubleToLongBits(row.w()));
			update(digest, number, Double.doubleToLongBits(row.h()));
			update(digest, number, code(row.state()));
			digest.update(row.person().getBytes(StandardCharsets.UTF_8));
			digest.update((byte) 0);
			digest.update(row.cluster().getBytes(StandardCharsets.UTF_8));
			digest.update((byte) 0);
			update(digest, number, row.detected() ? 1 : 0);
			float[] embedding = row.embedding();
			update(digest, number, embedding == null ? -1 : embedding.length);
			if (embedding != null) {
				for (float value : embedding) {
					update(digest, number, Float.floatToIntBits(value));
				}
			}
		}
		long result = ByteBuffer.wrap(digest.digest()).getLong();
		return result == NONE ? 1 : result;
	}

	private static long hashOf(String text) {
		MessageDigest digest = sha256();
		digest.update(text.getBytes(StandardCharsets.UTF_8));
		return ByteBuffer.wrap(digest.digest()).getLong();
	}

	private static void update(MessageDigest digest, ByteBuffer buffer, long value) {
		buffer.clear();
		buffer.putLong(value);
		digest.update(buffer.array());
	}

	private static MessageDigest sha256() {
		try {
			return MessageDigest.getInstance("SHA-256");
		} catch (NoSuchAlgorithmException ex) {
			throw new IllegalStateException(ex);
		}
	}
}
