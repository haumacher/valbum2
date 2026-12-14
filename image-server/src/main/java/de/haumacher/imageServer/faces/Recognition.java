/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer.faces;

import de.haumacher.imageServer.index.SpaceIndex;
import de.haumacher.imageServer.shared.model.AlbumInfo;
import de.haumacher.imageServer.shared.model.FaceState;
import de.haumacher.imageServer.shared.model.FaceTag;
import de.haumacher.imageServer.shared.model.ImagePart;
import de.haumacher.imageServer.shared.model.Resource;
import de.haumacher.imageServer.upload.HashCache;
import de.haumacher.msgbuf.json.JsonReader;
import de.haumacher.msgbuf.server.io.ReaderAdapter;
import java.io.File;
import java.io.IOException;
import java.io.InputStreamReader;
import java.io.Reader;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLong;
import java.util.logging.Level;
import java.util.logging.Logger;

/**
 * Who the people of one space look like, and which unnamed face is most likely one of them, see
 * issue #127.
 *
 * <h2>The prototypes</h2>
 *
 * <p>
 * For every person of the space, the embeddings of the faces somebody <em>confirmed</em> as them,
 * wherever in the space they stand. Every one of them is read from two things that are already on
 * disk — the {@link FaceTag} in the album's <code>index.json</code>, which is the stored truth, and
 * the embedding in that album's {@link FaceCache}, which is cache — and matched against in memory.
 * </p>
 *
 * <p>
 * <b>Kept in the index of the space</b> (issue #264, the tables <code>face_albums</code> and
 * <code>face_prototypes</code> of {@link SpaceIndex}), so that a restart knows at once whom the
 * people look like, without an album being listed or walked: what is read into memory is written
 * through, per album, with a stamp of the three files it was read from. Like every table of that
 * index it is derived and no truth: the background compares the stamp of every album it visits
 * ({@link #refresh(File)}) and reads the album again where it differs, so an index that missed a
 * change (a process killed, a build that did not keep it, a sidecar written behind the server's
 * back) is put right by the next walk. The biometrics stay with the space and in its own folder:
 * the index lives in <code>.valbum/index/</code>, is no part of a backup, and holds the embeddings of
 * confirmed faces only.
 * </p>
 *
 * <p>
 * A tag and a detection are two different statements about one face and are brought together here
 * exactly as {@link FaceTags} brings them together on the way out: by the box they are both written
 * in, overlapping by more than {@link FaceTags#IOU_MATCH}. Nothing is ever recomputed from pixels
 * here — a confirmed face whose detection the cache does not hold (a cache thrown away, a model
 * that no longer finds it, a machine without a detector) simply contributes nothing until the album
 * is looked at again. That is why a suggestion may come and go with the cache while a decision
 * never does.
 * </p>
 *
 * <h2>Where they come from</h2>
 *
 * <p>
 * Per album, and always the whole album at once, so that a contribution is <em>replaced</em> rather
 * than accumulated and a decision taken back leaves nothing behind. What the index of the space
 * holds is read when the recognition is created; after that, these places hand an album in:
 * </p>
 *
 * <ul>
 * <li>the detection of the background, at the end of every album it looks at
 * ({@link FaceIndex#step()}, and {@link FaceIndex#indexNow()} for the tests), and the step behind
 * it that compares the stamps of every album ({@link FaceIndex#prototypeStep()},
 * {@link #refresh(File)}), on the one low-priority thread the space already has;</li>
 * <li>a move, a delete, a purge or a rename of folders, which reads the trees again
 * ({@link #treeChanged(File, boolean)});</li>
 * <li>every listing of an album, from {@link FaceIndex#derive(AlbumInfo, File, PeopleStore)}, which
 * has read the two sidecars for its own sake anyway, so this costs no file access at all and keeps
 * an album that was moved, renamed or written behind the server's back current;</li>
 * <li>the moment a decision lands, from <code>?action=tag-faces</code>, so that the very next
 * listing of <em>another</em> album reflects it without waiting for any walk.</li>
 * </ul>
 *
 * <h2>The faces (issue #341)</h2>
 *
 * <p>
 * The same reads of an album fill the {@link FaceStore} too: every face of the album, its decision
 * and the person the rule suggests for it, under the same stamp, so that the search and the album
 * answer can look a suggestion up instead of computing it. An album whose faces the store has not
 * read yet (an index of the build before) counts as not read at all, and the walk reads it. A
 * listing only compares, see {@link #put(File, AlbumInfo, FaceCache, Map)}.
 * </p>
 *
 * <h2>The rule</h2>
 *
 * <p>
 * For a detection that carries no decision at all: the cosine similarity to the nearest prototype
 * of every person; the best person is suggested when that similarity reaches
 * {@link #threshold()} <em>and</em> leads the second-best person by {@link #margin()}. Two numbers
 * and not one, because the threshold alone answers &quot;this looks like Anna&quot; while the
 * margin answers &quot;and it does not look just as much like Annie&quot;, and a suggestion that
 * cannot tell two sisters apart is worse than none.
 * </p>
 *
 * <p>
 * <b>A face that carries any decision is never suggested anybody</b> — neither one confirmed
 * (it <em>is</em> that person, which is not a guess), nor one rejected, nor one somebody said is no
 * face at all. For the rejected one that is a deliberate choice: the wire carries one person and
 * one state per face (see {@link de.haumacher.imageServer.shared.model.FaceInfo}), a rejection
 * already occupies both, and overwriting them with a guess would erase a decision somebody made in
 * order to put a different guess in its place. So a rejection is not only &quot;never this person
 * again&quot;, it is &quot;never a suggestion again&quot; for that face; whoever knows who it is
 * names them, which is the same one click in the editor either way.
 * </p>
 *
 * <p>
 * A person merged away resolves to the survivor before anything is compared, so both sets of
 * prototypes count for the survivor and a merge is felt at once, without a single album being
 * rewritten — the same resolution {@link FaceTags#person(String, PeopleStore)} does. It happens
 * when a {@link Match} is built and never when a prototype is stored, because a merge does not pass
 * through here at all.
 * </p>
 *
 * <p>
 * Nothing here is ever written to a sidecar. A suggestion is derived at request time, every time,
 * and vanishes when the model changes, when the cache is thrown away or when somebody decides
 * otherwise. A suggestion is a face, and a face is answered only on an album the caller may see,
 * to a member of the space, see {@link FaceIndex}.
 * </p>
 *
 * @author <a href="mailto:haui@haumacher.de">Bernhard Haumacher</a>
 */
public class Recognition {

	private static final Logger LOG = Logger.getLogger(Recognition.class.getName());

	/**
	 * The system property the similarity threshold is read from.
	 *
	 * <p>
	 * A property and never a setting of the user interface, see issue #127: it is a property of the
	 * model, not a taste, and somebody who tunes it wants it to hold for the whole server.
	 * </p>
	 */
	public static final String THRESHOLD_PROPERTY = "valbum.faceThreshold";

	/** The system property the margin to the second-best person is read from. */
	public static final String MARGIN_PROPERTY = "valbum.faceMargin";

	/**
	 * How similar a face must be to a person's nearest confirmed face to be suggested as them.
	 *
	 * <p>
	 * The cosine threshold SFace is published with, the very number {@link Clustering#THRESHOLD}
	 * groups an album's faces by: what counts as &quot;the same person&quot; must not depend on
	 * whether the two faces happen to stand in one album.
	 * </p>
	 */
	public static final double DEFAULT_THRESHOLD = Clustering.THRESHOLD;

	/**
	 * How far the best person must lead the second-best one for the best one to be suggested.
	 *
	 * <p>
	 * A tenth of the threshold itself, which is about what two photographs of one person differ by
	 * when the light changes; two <em>different</em> people this close to one face are two people
	 * the numbers cannot tell apart, and then the honest answer is no suggestion at all. A person
	 * with no rival is never held back by this — there is no second-best to lead.
	 * </p>
	 */
	public static final double DEFAULT_MARGIN = 0.05;

	/** One confirmed face, as it is remembered here. */
	public static final class Prototype {

		private final String _person;

		private final float[] _embedding;

		/**
		 * Creates a {@link Prototype}.
		 *
		 * @param person
		 *        The stored {@link FaceTag#getPerson() id}, never resolved: a merge is felt when a
		 *        {@link Match} is built, so that it needs nothing here to be rebuilt.
		 * @param embedding
		 *        The numbers the recogniser described the face with; stored normalised, so that a
		 *        comparison is one dot product.
		 */
		public Prototype(String person, float[] embedding) {
			_person = person == null ? "" : person;
			_embedding = normalised(embedding);
		}

		/** Whom this face was confirmed as. */
		public String getPerson() {
			return _person;
		}

		/** The normalised embedding of this face. */
		public float[] getEmbedding() {
			return _embedding;
		}

		boolean sameAs(Prototype other) {
			return _person.equals(other._person) && Arrays.equals(_embedding, other._embedding);
		}
	}

	/** The prototypes of one album, by its absolute path. */
	private final ConcurrentHashMap<String, List<Prototype>> _byFolder = new ConcurrentHashMap<>();

	/**
	 * Which model the prototypes in hand describe.
	 *
	 * <p>
	 * An embedding of one model says nothing about an embedding of another, so everything is
	 * dropped the moment the stamp changes rather than being compared across models. In practice
	 * the {@link FaceCache} has already refused to read the old numbers, and this is the second
	 * lock on the same door.
	 * </p>
	 */
	private volatile String _model = FaceDetection.MODEL;

	/** The prototypes flattened for matching, <code>null</code> while it has to be rebuilt. */
	private volatile Flat _flat;

	/** Counts every change of the prototypes, see {@link #version()}. */
	private volatile long _version;

	/** The prototypes changed: the flat copy is built again, and the {@link #version()} moves on. */
	private void changed() {
		_flat = null;
		_version++;
	}

	/**
	 * A number that changes whenever the prototypes do, before anything else is done about the
	 * change: a {@link #matcher(PeopleStore) matcher} built while it stood still describes the
	 * prototypes of that moment. Only compared for equality.
	 */
	public long version() {
		return _version;
	}

	/** The stamp of an album whose stamp nobody checked: never the stamp of any album. */
	static final long UNVERIFIED = 0;

	/** The root of the space, <code>null</code> for a recognition kept in memory alone. */
	private final Path _root;

	/** Where the prototypes are kept across a restart, <code>null</code> for none. */
	private final SpaceIndex _store;

	/**
	 * The stamp of every album the index holds, by its path relative to {@link #_root}, see
	 * {@link #stampOf(File)}; {@link #UNVERIFIED} for one of another model or written by a request.
	 * Guarded by <code>this</code>.
	 */
	private final Map<String, Long> _stamps = new HashMap<>();

	/** How many albums were read from their sidecars, for the tests. */
	private final AtomicInteger _reads = new AtomicInteger();

	/**
	 * The faces of every album and what the rule suggests for each (issue #341), kept beside the
	 * prototypes and filled by the very same reads; <code>null</code> for a recognition in memory
	 * alone.
	 */
	private final FaceStore _faces;

	/**
	 * The hash of the faces the face store holds of every album, by its path relative to
	 * {@link #_root}, see {@link FaceStore.Album#hash()}; an album missing here has its faces not read
	 * yet. Guarded by <code>this</code>.
	 */
	private final Map<String, Long> _facesHash = new HashMap<>();

	/** Creates the recognition of one space in memory alone; nothing is read until an album is handed in. */
	public Recognition() {
		this(null, null);
	}

	/**
	 * Creates the recognition of one space, kept in the given index, and reads what it holds; the
	 * faces are kept as well, see {@link FaceStore}.
	 *
	 * @param root
	 *        The root of the space, which the paths in the index are relative to.
	 * @param store
	 *        The index of the space, <code>null</code> for a recognition in memory alone.
	 */
	public Recognition(Path root, SpaceIndex store) {
		this(root, store, () -> true);
	}

	/**
	 * Creates the recognition of one space, kept in the given index, and reads what it holds.
	 *
	 * @param root
	 *        The root of the space, which the paths in the index are relative to.
	 * @param store
	 *        The index of the space, <code>null</code> for a recognition in memory alone.
	 * @param facesActive
	 *        Whether the space looks for faces at the moment: only then are the faces kept, see
	 *        {@link FaceStore}. The prototypes are kept either way.
	 */
	public Recognition(Path root, SpaceIndex store, java.util.function.BooleanSupplier facesActive) {
		_root = root == null ? null : root.toAbsolutePath().normalize();
		_store = _root == null ? null : store;
		_faces = _store == null ? null : new FaceStore(_root, _store, this, facesActive);
		load();
	}

	/** The faces of the space and their matches, see {@link FaceStore}; <code>null</code> in memory alone. */
	public FaceStore faceStore() {
		return _faces;
	}

	/**
	 * The path of the given folder relative to the root of the space, as the face store names its
	 * albums; <code>null</code> outside it or for a recognition in memory alone.
	 */
	public String pathOf(File folder) {
		return _store == null ? null : relative(folder);
	}

	/**
	 * Whether the face store holds the faces of the given folder as read from its files at the given
	 * {@link #stampOf(File) stamp}: the stamp the background (or a read of the album's own files)
	 * recorded, and faces stored with it. What the album answer asks before it answers from the store
	 * (issue #341), see {@link FaceIndex#derive(AlbumInfo, File, PeopleStore)}.
	 */
	public synchronized boolean holds(File folder, long stamp) {
		String path = pathOf(folder);
		if (path == null || stamp == UNVERIFIED) {
			return false;
		}
		Long known = _stamps.get(path);
		return known != null && known.longValue() == stamp && _facesHash.containsKey(path);
	}

	/** The hash of the faces the face store holds of the given folder, <code>null</code> for none. */
	public synchronized Long facesHash(File folder) {
		String path = pathOf(folder);
		return path == null ? null : _facesHash.get(path);
	}

	/** Whether the faces are kept at the moment, see {@link FaceStore}. */
	private boolean facesActive() {
		return _faces != null && _faces.isActive();
	}

	/** Reads what the index holds into memory, see {@link Recognition}. */
	private void load() {
		if (_store == null) {
			return;
		}
		// Faces of a layout before this build's count as not read, see FaceStore#ROWS_KEY.
		_faces.upgrade();
		String model = FaceDetection.MODEL;
		Map<String, Long> stamps = new HashMap<>();
		Map<String, Long> facesHash = new HashMap<>();
		Map<String, List<Prototype>> byFolder = new HashMap<>();
		boolean read = _store.read(connection -> {
			try (Statement statement = connection.createStatement()) {
				try (ResultSet rows = statement.executeQuery("SELECT path, stamp, model, faces FROM face_albums")) {
					while (rows.next()) {
						// An album of another model is known, and read again by the background.
						boolean current = model.equals(rows.getString(3));
						stamps.put(rows.getString(1), Long.valueOf(current ? rows.getLong(2) : UNVERIFIED));
						long faces = rows.getLong(4);
						if (current && !rows.wasNull()) {
							facesHash.put(rows.getString(1), Long.valueOf(faces));
						}
					}
				}
			}
			try (PreparedStatement select = connection.prepareStatement("SELECT p.album, p.person, p.embedding "
				+ "FROM face_prototypes p JOIN face_albums a ON a.path = p.album WHERE a.model = ? ORDER BY p.album, p.n")) {
				select.setString(1, model);
				try (ResultSet rows = select.executeQuery()) {
					while (rows.next()) {
						byFolder.computeIfAbsent(rows.getString(1), key -> new ArrayList<>())
							.add(new Prototype(rows.getString(2), floats(rows.getBytes(3))));
					}
				}
			}
			return Boolean.TRUE;
		}, Boolean.FALSE).booleanValue();
		if (!read) {
			return;
		}
		synchronized (this) {
			_stamps.putAll(stamps);
			_facesHash.putAll(facesHash);
			for (Map.Entry<String, List<Prototype>> entry : byFolder.entrySet()) {
				_byFolder.put(absolute(entry.getKey()), entry.getValue());
			}
			changed();
		}
		_faces.loaded();
	}

	/** How many confirmed faces are remembered altogether. */
	public int size() {
		return flat()._persons.length;
	}

	/** Whether nothing at all is known about anybody yet. */
	public boolean isEmpty() {
		return size() == 0;
	}

	// --- What is remembered. ---

	/**
	 * Replaces what the given album contributes, reading its decisions from its own sidecar.
	 *
	 * <p>
	 * What the walk uses, where no album has been read for any other reason. An album without a
	 * sidecar carries no decision and therefore contributes nothing.
	 * </p>
	 */
	public void observe(File folder) {
		// Before reading: a file written meanwhile leaves a stamp behind that is not its own, and
		// the album is read again on the next visit.
		long stamp = stampOf(folder);
		_reads.incrementAndGet();
		AlbumInfo album = sidecarOf(folder);
		if (facesActive()) {
			// One read fills both: the album's faces need its two caches whether anybody is named
			// in it or not.
			FaceCache cache = new FaceCache(folder);
			Map<String, String> hashByName = new HashCache(folder).storedHashByName();
			put(folder, album == null ? Collections.<Prototype> emptyList() : collect(album, cache, hashByName),
				FaceStore.Album.of(album, cache, hashByName), stamp);
			return;
		}
		put(folder, album == null ? Collections.<Prototype> emptyList() : collect(folder, album), null, stamp);
	}

	/**
	 * Reads the given album again where any of the files its prototypes were read from changed
	 * since, or where it was never read; what the background does with every album it visits, see
	 * {@link Recognition}.
	 *
	 * @return Whether it was read.
	 */
	public boolean refresh(File folder) {
		String path = relative(folder);
		if (path == null) {
			return false;
		}
		if (!folder.isDirectory()) {
			removeTree(path);
			return false;
		}
		long now = stampOf(folder);
		synchronized (this) {
			Long known = _stamps.get(path);
			if (known != null && known.longValue() == now && (!facesActive() || _facesHash.containsKey(path))) {
				return false;
			}
		}
		observe(folder);
		return true;
	}

	/**
	 * Reads the given folder and every folder below it again where it changed, and forgets what is
	 * gone of it: a move, a delete, a purge or a rename rearranged the tree.
	 *
	 * @param read
	 *        Whether to read what changed, or only to forget what is gone: a space that looks for
	 *        no faces keeps what it knew, and reads nothing.
	 */
	public void treeChanged(File folder, boolean read) {
		String path = relative(folder);
		if (path == null) {
			return;
		}
		Set<String> seen = new HashSet<>();
		for (File below : de.haumacher.imageServer.pipeline.FolderPipeline.tree(folder)) {
			String known = relative(below);
			seen.add(known);
			if (read) {
				refresh(below);
			}
		}
		for (String known : knownBelow(path)) {
			if (!seen.contains(known)) {
				removeTree(known);
			}
		}
	}

	/**
	 * Forgets every album that is gone or no part of the walked library, see
	 * {@link de.haumacher.imageServer.pipeline.FolderPipeline.Step#retain(Set)}.
	 */
	public void retain(Set<String> paths) {
		for (String known : knownBelow("")) {
			if (!new File(_root.toFile(), known).isDirectory()
				|| (!paths.contains(known) && !de.haumacher.imageServer.LibraryFiles.isLibraryPath(known))) {
				removeTree(known);
			}
		}
	}

	/** How many albums were read from their sidecars since this recognition was created; for the tests. */
	public int reads() {
		return _reads.get();
	}

	/**
	 * Replaces what the given album contributes by what the given album says today.
	 *
	 * @param album
	 *        The album as it is stored — its {@link ImagePart#getTags() tags} are read and nothing
	 *        else.
	 */
	public void observe(File folder, AlbumInfo album) {
		if (facesActive()) {
			observe(folder, album, new FaceCache(folder), new HashCache(folder).storedHashByName());
			return;
		}
		put(folder, collect(folder, album));
	}

	/**
	 * Replaces what the given album contributes, its faces included, by what the given album and
	 * its two sidecars say: the album as it is stored, whole — never one cut down for a caller.
	 *
	 * @param cache
	 *        What the detector found in this album.
	 * @param hashByName
	 *        Which contents each file of this album holds.
	 */
	public void observe(File folder, AlbumInfo album, FaceCache cache, Map<String, String> hashByName) {
		put(folder, collect(album, cache, hashByName),
			facesActive() ? FaceStore.Album.of(album, cache, hashByName) : null, UNVERIFIED);
	}

	/**
	 * What a listing hands in, see {@link FaceIndex#derive(AlbumInfo, File, PeopleStore)}: compared,
	 * never written.
	 *
	 * <p>
	 * The album of a listing is the one the caller may see — a member who sees less of it, or an
	 * administrator looking at it as somebody else, is answered fewer photographs — so it is no
	 * description of the album: its prototypes and faces would drop those of every photograph the
	 * caller does not see. Where they differ from what is kept (an album moved, renamed or written
	 * behind the server's back, or one cut down for the caller), the album is read again from its own
	 * files at once ({@link #refresh(File)}, which reads nothing where the files did not change). A
	 * listing of an album nothing changed in writes nothing and reads nothing.
	 * </p>
	 *
	 * @param cache
	 *        What the detector found in this album.
	 * @param hashByName
	 *        Which contents each file of this album holds.
	 */
	public void put(File folder, AlbumInfo album, FaceCache cache, Map<String, String> hashByName) {
		List<Prototype> prototypes = collect(album, cache, hashByName);
		String path = relative(folder);
		boolean differs;
		synchronized (this) {
			differs = !same(_byFolder.get(folder.getAbsolutePath()), prototypes);
			if (!differs && facesActive() && path != null) {
				Long known = _facesHash.get(path);
				differs = known == null || known.longValue() != FaceStore.Album.of(album, cache, hashByName).hash();
			}
		}
		if (!differs) {
			return;
		}
		if (_root == null) {
			// No files to read: the album handed in is all there is.
			put(folder, prototypes);
		} else {
			refresh(folder);
		}
	}

	/**
	 * Replaces what the given album contributes by the given prototypes.
	 *
	 * <p>
	 * The one place anything is remembered. Per album and always wholesale: a decision taken back
	 * disappears because the album is described afresh, never because somebody found the entry it
	 * had left behind.
	 * </p>
	 *
	 * <p>
	 * The caller read the prototypes from somewhere else than the files on disk (the album of the
	 * cache): a change is written through to the index with a stamp nobody checked, so that the
	 * background reads the album itself on its next visit, see {@link #put(File, List, long)}.
	 * </p>
	 */
	public void put(File folder, List<Prototype> prototypes) {
		put(folder, prototypes, null, UNVERIFIED);
	}

	/**
	 * The one place anything is remembered, in memory and in the index, see
	 * {@link #put(File, List)}.
	 *
	 * @param faces
	 *        The faces of the album, see {@link FaceStore}; <code>null</code> to leave what the face
	 *        store holds of it as it is (it is not kept at the moment, or the caller read no faces).
	 * @param stamp
	 *        The {@link #stampOf(File) stamp} of the files the prototypes were read from, taken
	 *        before they were read; {@link #UNVERIFIED} where the caller read them from somewhere
	 *        else (the album of the cache), which keeps the stamp in the index where nothing
	 *        changed.
	 */
	private synchronized void put(File folder, List<Prototype> prototypes, FaceStore.Album faces, long stamp) {
		String model = FaceDetection.MODEL;
		if (!model.equals(_model)) {
			// Another model described these faces; not one of its numbers is comparable to one of
			// this model's.
			_byFolder.clear();
			_stamps.replaceAll((path, known) -> Long.valueOf(UNVERIFIED));
			_facesHash.clear();
			_model = model;
			changed();
		}
		String key = folder.getAbsolutePath();
		List<Prototype> previous;
		if (prototypes.isEmpty()) {
			previous = _byFolder.remove(key);
		} else {
			previous = _byFolder.put(key, new ArrayList<>(prototypes));
		}
		boolean same = same(previous, prototypes);
		if (!same) {
			changed();
		}
		// The work this hands to the background is recorded in the same transaction as the album,
		// see FaceStore#PENDING_KEY.
		String token = !same && facesActive() ? _faces.newToken() : null;
		boolean recorded = false;
		try {
			recorded = keep(folder, prototypes, same, faces, stamp, model, token);
		} finally {
			if (!same && _faces != null) {
				// Whatever the index made of it: the recognition in memory changed, and so may the
				// matches of every other album.
				_faces.prototypesChanged(added(prototypes, previous), added(previous, prototypes), token, recorded);
			}
		}
	}

	/**
	 * Writes what {@link #put(File, List, FaceStore.Album, long)} remembered through to the index.
	 *
	 * @param token
	 *        The token of the work the change hands to the background, written in the same
	 *        transaction; <code>null</code> for none.
	 * @return Whether the token was committed with the album.
	 */
	private boolean keep(File folder, List<Prototype> prototypes, boolean same, FaceStore.Album faces, long stamp,
			String model, String token) {
		String path = _store == null ? null : relative(folder);
		if (path == null) {
			return false;
		}
		boolean keepFaces = faces != null && facesActive();
		Long knownFaces = _facesHash.get(path);
		boolean sameFaces = !keepFaces || (knownFaces != null && knownFaces.longValue() == faces.hash());
		Long known = _stamps.get(path);
		if (known == null && prototypes.isEmpty() && stamp == UNVERIFIED && (!keepFaces || faces.isEmpty())) {
			// Nothing to keep, and nothing anybody checked: an album the index does not know is one
			// not read yet anyway.
			return false;
		}
		long stored = stamp != UNVERIFIED ? stamp : (same && known != null ? known.longValue() : UNVERIFIED);
		if (same && sameFaces && known != null && known.longValue() == stored) {
			return false;
		}
		_stamps.put(path, Long.valueOf(stored));
		FaceStore.Album written = keepFaces && !sameFaces ? faces : null;
		boolean committed;
		synchronized (_faces.lock()) {
			// The album's own faces are judged at once, with the prototypes as they are now.
			Match match = written == null ? null : matcher(_faces.people());
			FaceStore.Written result = new FaceStore.Written();
			committed = _store.write(connection -> {
				store(connection, path, prototypes, stored, model, keepFaces ? Long.valueOf(faces.hash()) : null);
				if (written != null) {
					_faces.writeAlbum(connection, path, written, match, result);
				}
				if (token != null) {
					FaceStore.writeToken(connection, token);
				}
			});
			if (committed && written != null) {
				_facesHash.put(path, Long.valueOf(written.hash()));
				_faces.albumWritten(path, result);
			}
		}
		if (!committed) {
			// The index keeps what it had; the background reads the album again.
			_stamps.remove(path);
			_facesHash.remove(path);
		}
		return committed && token != null;
	}

	/** The prototypes of the first list that the second does not hold, each as often as it is missing. */
	private static List<Prototype> added(List<Prototype> now, List<Prototype> before) {
		List<Prototype> result = new ArrayList<>();
		if (now == null) {
			return result;
		}
		List<Prototype> rest = before == null ? new ArrayList<>() : new ArrayList<>(before);
		for (Prototype prototype : now) {
			int found = -1;
			for (int n = 0; n < rest.size(); n++) {
				if (rest.get(n).sameAs(prototype)) {
					found = n;
					break;
				}
			}
			if (found >= 0) {
				rest.remove(found);
			} else {
				result.add(prototype);
			}
		}
		return result;
	}

	/**
	 * Writes what the album at the given path contributes, as one transaction.
	 *
	 * @param faces
	 *        The hash of the album's faces to record, see {@link FaceStore.Album#hash()};
	 *        <code>null</code> to leave the one recorded as it is.
	 */
	private static void store(Connection connection, String path, List<Prototype> prototypes, long stamp, String model,
			Long faces) throws SQLException {
		if (faces == null) {
			try (PreparedStatement album =
				connection.prepareStatement("MERGE INTO face_albums (path, stamp, model) KEY (path) VALUES (?, ?, ?)")) {
				album.setString(1, path);
				album.setLong(2, stamp);
				album.setString(3, model);
				album.executeUpdate();
			}
		} else {
			try (PreparedStatement album = connection
				.prepareStatement("MERGE INTO face_albums (path, stamp, model, faces) KEY (path) VALUES (?, ?, ?, ?)")) {
				album.setString(1, path);
				album.setLong(2, stamp);
				album.setString(3, model);
				album.setLong(4, faces.longValue());
				album.executeUpdate();
			}
		}
		try (PreparedStatement delete = connection.prepareStatement("DELETE FROM face_prototypes WHERE album = ?")) {
			delete.setString(1, path);
			delete.executeUpdate();
		}
		if (prototypes.isEmpty()) {
			return;
		}
		try (PreparedStatement insert = connection
			.prepareStatement("INSERT INTO face_prototypes (album, n, person, embedding) VALUES (?, ?, ?, ?)")) {
			int n = 0;
			for (Prototype prototype : prototypes) {
				insert.setString(1, path);
				insert.setInt(2, n++);
				insert.setString(3, prototype.getPerson());
				insert.setBytes(4, bytes(prototype.getEmbedding()));
				insert.addBatch();
			}
			insert.executeBatch();
		}
	}

	/**
	 * Forgets everything the given album contributed, in the index as well: the cache it was read
	 * from was thrown away, and the background reads the album again.
	 */
	public void forget(File folder) {
		List<Prototype> gone;
		synchronized (this) {
			gone = _byFolder.remove(folder.getAbsolutePath());
			if (gone != null) {
				changed();
			}
		}
		String path = _store == null ? null : relative(folder);
		String token = gone != null && facesActive() ? _faces.newToken() : null;
		boolean recorded = path != null && remove(path, false, token);
		if (gone != null && _faces != null) {
			_faces.prototypesChanged(Collections.emptyList(), gone, token, recorded);
		}
	}

	/** Forgets the album at the given path (relative to the root) and every album below it. */
	public void removeTree(String path) {
		if (_root == null) {
			return;
		}
		List<Prototype> gone = new ArrayList<>();
		synchronized (this) {
			String key = absolute(path);
			String prefix = key.endsWith(File.separator) ? key : key + File.separator;
			for (java.util.Iterator<Map.Entry<String, List<Prototype>>> it = _byFolder.entrySet().iterator(); it.hasNext();) {
				Map.Entry<String, List<Prototype>> entry = it.next();
				String folder = entry.getKey();
				if (folder.equals(key) || folder.startsWith(prefix)) {
					gone.addAll(entry.getValue());
					it.remove();
					changed();
				}
			}
		}
		String token = !gone.isEmpty() && facesActive() ? _faces.newToken() : null;
		boolean recorded = _store != null && remove(path, true, token);
		if (!gone.isEmpty() && _faces != null) {
			_faces.prototypesChanged(Collections.emptyList(), gone, token, recorded);
		}
	}

	/**
	 * Forgets what the index holds of the album at the given path, and of the albums below it.
	 *
	 * @param token
	 *        The token of the work this hands to the background, written in the same transaction;
	 *        <code>null</code> for none.
	 * @return Whether the token was committed with the removal.
	 */
	private synchronized boolean remove(String path, boolean tree, String token) {
		String below = path.isEmpty() ? "" : path + "/";
		_stamps.keySet().removeIf(known -> known.equals(path) || (tree && (path.isEmpty() || known.startsWith(below))));
		_facesHash.keySet().removeIf(known -> known.equals(path) || (tree && (path.isEmpty() || known.startsWith(below))));
		synchronized (_faces.lock()) {
			boolean committed = removeLocked(path, tree, token);
			// The rows went with the albums (ON DELETE CASCADE); their vectors go after them.
			_faces.albumsRemoved(path, tree);
			return committed && token != null;
		}
	}

	private boolean removeLocked(String path, boolean tree, String token) {
		return _store.write(connection -> {
			if (token != null) {
				FaceStore.writeToken(connection, token);
			}
			if (tree && path.isEmpty()) {
				try (Statement delete = connection.createStatement()) {
					delete.executeUpdate("DELETE FROM face_albums");
				}
				return;
			}
			try (PreparedStatement delete = connection.prepareStatement(tree
				? "DELETE FROM face_albums WHERE path = ? OR path LIKE ? ESCAPE '\\'"
				: "DELETE FROM face_albums WHERE path = ?")) {
				delete.setString(1, path);
				if (tree) {
					delete.setString(2, path.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_") + "/%");
				}
				delete.executeUpdate();
			}
		});
	}

	/** The paths of the albums the index holds at or below the given one. */
	private synchronized List<String> knownBelow(String path) {
		List<String> result = new ArrayList<>();
		String below = path + "/";
		for (String known : _stamps.keySet()) {
			if (path.isEmpty() || known.equals(path) || known.startsWith(below)) {
				result.add(known);
			}
		}
		return result;
	}

	/**
	 * A number that changes when any of the files the prototypes of the given album are read from
	 * changes: its <code>index.json</code>, its {@link FaceCache} and its
	 * <code>.hashes.json</code>, by their modification times and sizes, and the model; never
	 * {@link #UNVERIFIED}.
	 */
	static long stampOf(File folder) {
		long result = FaceDetection.MODEL.hashCode();
		for (File file : new File[] { new File(folder, "index.json"), FaceCache.file(folder),
			new File(folder, HashCache.FILE_NAME) }) {
			result = 31 * result + file.lastModified();
			result = 31 * result + file.length();
		}
		return result == UNVERIFIED ? 1 : result;
	}

	/** The path of the given folder relative to the root, <code>null</code> outside it. */
	private String relative(File folder) {
		if (_root == null) {
			return null;
		}
		Path path = folder.toPath().toAbsolutePath().normalize();
		if (!path.startsWith(_root)) {
			return null;
		}
		return _root.relativize(path).toString().replace(File.separatorChar, '/');
	}

	/** The absolute path of the folder at the given path relative to the root, as a key of memory. */
	private String absolute(String path) {
		return path.isEmpty() ? _root.toFile().getAbsolutePath()
			: _root.resolve(path.replace('/', File.separatorChar)).toFile().getAbsolutePath();
	}

	/** The given normalised embedding as it is stored, four bytes per number. */
	static byte[] bytes(float[] embedding) {
		ByteBuffer buffer = ByteBuffer.allocate(4 * embedding.length).order(ByteOrder.LITTLE_ENDIAN);
		for (float value : embedding) {
			buffer.putFloat(value);
		}
		return buffer.array();
	}

	/** The embedding stored as the given bytes, see {@link #bytes(float[])}. */
	static float[] floats(byte[] bytes) {
		ByteBuffer buffer = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN);
		float[] result = new float[bytes.length / 4];
		for (int n = 0; n < result.length; n++) {
			result[n] = buffer.getFloat();
		}
		return result;
	}

	private static boolean same(List<Prototype> previous, List<Prototype> current) {
		if (previous == null) {
			return current.isEmpty();
		}
		if (previous.size() != current.size()) {
			return false;
		}
		for (int n = 0; n < current.size(); n++) {
			if (!previous.get(n).sameAs(current.get(n))) {
				return false;
			}
		}
		return true;
	}

	/**
	 * The confirmed faces of the given album, read from its own cache.
	 *
	 * <p>
	 * The two small sidecars of the album; a caller that has read them already hands them in, see
	 * {@link #collect(AlbumInfo, FaceCache, Map)}.
	 * </p>
	 */
	public List<Prototype> collect(File folder, AlbumInfo album) {
		if (!hasConfirmation(album)) {
			// Neither sidecar is opened for an album nobody has named anybody in, which is most of
			// them.
			return Collections.emptyList();
		}
		return collect(album, new FaceCache(folder), new HashCache(folder).storedHashByName());
	}

	/**
	 * The confirmed faces of the given album, from the two sidecars the caller has already read.
	 *
	 * @param cache
	 *        What the detector found in this album, <code>null</code> where nothing was detected.
	 * @param hashByName
	 *        Which contents each file of this album holds, the key the cache is written under.
	 */
	public static List<Prototype> collect(AlbumInfo album, FaceCache cache, Map<String, String> hashByName) {
		if (cache == null || cache.isEmpty()) {
			return Collections.emptyList();
		}
		List<Prototype> result = new ArrayList<>();
		for (ImagePart image : FaceIndex.imagesOf(album)) {
			if (image.getTags().isEmpty()) {
				continue;
			}
			String hash = hashByName.get(image.getName());
			if (hash == null) {
				continue;
			}
			List<FaceCache.Face> faces = cache.facesOf(hash);
			if (faces.isEmpty()) {
				continue;
			}
			for (FaceTag tag : image.getTags()) {
				if (tag.getState() != FaceState.CONFIRMED || tag.getPerson().isEmpty()) {
					continue;
				}
				FaceCache.Face face = matching(faces, tag);
				if (face == null || face.getEmbedding().length == 0) {
					// A decision whose detection is not in the cache: answered as a face all the
					// same (see FaceTags), but there are no numbers to compare anybody to.
					continue;
				}
				result.add(new Prototype(tag.getPerson(), face.getEmbedding()));
			}
		}
		return result;
	}

	/** Whether anybody at all is confirmed in the given album. */
	private static boolean hasConfirmation(AlbumInfo album) {
		for (ImagePart image : FaceIndex.imagesOf(album)) {
			for (FaceTag tag : image.getTags()) {
				if (tag.getState() == FaceState.CONFIRMED && !tag.getPerson().isEmpty()) {
					return true;
				}
			}
		}
		return false;
	}

	/** The detection the given decision is about, <code>null</code> when the cache holds none. */
	private static FaceCache.Face matching(List<FaceCache.Face> faces, FaceTag tag) {
		FaceCache.Face best = null;
		double bestOverlap = FaceTags.IOU_MATCH;
		for (FaceCache.Face face : faces) {
			double overlap = FaceTags.iou(face.getX(), face.getY(), face.getW(), face.getH(),
				tag.getX(), tag.getY(), tag.getW(), tag.getH());
			if (overlap > bestOverlap) {
				bestOverlap = overlap;
				best = face;
			}
		}
		return best;
	}

	/** The album stored in the given folder, <code>null</code> when none is. */
	private static AlbumInfo sidecarOf(File folder) {
		File file = new File(folder, "index.json");
		if (!file.isFile()) {
			return null;
		}
		try (Reader reader =
			new InputStreamReader(Files.newInputStream(file.toPath()), StandardCharsets.UTF_8)) {
			Resource resource = Resource.readResource(new JsonReader(new ReaderAdapter(reader)));
			return resource instanceof AlbumInfo ? (AlbumInfo) resource : null;
		} catch (IOException | RuntimeException ex) {
			// A sidecar that cannot be read is the resource cache's business to complain about;
			// here it simply means that nobody is known to be in this album.
			LOG.log(Level.FINE, "Cannot read the decisions of '" + folder + "': " + ex.getMessage(), ex);
			return null;
		}
	}

	// --- Matching. ---

	/** The prototypes of every album in one array each, built once and kept until something moves. */
	private static final class Flat {

		final float[][] _embeddings;

		final String[] _persons;

		Flat(float[][] embeddings, String[] persons) {
			_embeddings = embeddings;
			_persons = persons;
		}
	}

	private Flat flat() {
		Flat result = _flat;
		if (result != null) {
			return result;
		}
		synchronized (this) {
			result = _flat;
			if (result != null) {
				return result;
			}
			int count = 0;
			for (List<Prototype> folder : _byFolder.values()) {
				count += folder.size();
			}
			float[][] embeddings = new float[count][];
			String[] persons = new String[count];
			int n = 0;
			for (List<Prototype> folder : _byFolder.values()) {
				for (Prototype prototype : folder) {
					embeddings[n] = prototype.getEmbedding();
					persons[n] = prototype.getPerson();
					n++;
				}
			}
			result = new Flat(embeddings, persons);
			_flat = result;
			return result;
		}
	}

	/**
	 * What every face of one album is compared against, with the merges of the moment applied.
	 *
	 * <p>
	 * Built once per album answer and used for every face in it: the prototypes themselves are
	 * shared with this object, only the resolution of the ids is done here, which is one lookup per
	 * <em>distinct</em> person and not one per prototype.
	 * </p>
	 *
	 * @param people
	 *        The register a stored id is resolved through, <code>null</code> when there is none.
	 */
	public Match matcher(PeopleStore people) {
		Flat flat = flat();
		int count = flat._persons.length;
		if (count == 0) {
			return Match.NONE;
		}
		Map<String, Integer> byId = new LinkedHashMap<>();
		List<String> ids = new ArrayList<>();
		int[] person = new int[count];
		for (int n = 0; n < count; n++) {
			String resolved = FaceTags.person(flat._persons[n], people);
			Integer index = byId.get(resolved);
			if (index == null) {
				index = Integer.valueOf(ids.size());
				byId.put(resolved, index);
				ids.add(resolved);
			}
			person[n] = index.intValue();
		}
		return new Match(flat._embeddings, person, ids.toArray(new String[ids.size()]), threshold(), margin());
	}

	/** How many persons a face is answered as its candidates, see issue #340. */
	public static final int CANDIDATES = 2;

	/**
	 * What {@link Match#assign(List, Set, int)} answers for one undecided face of a photograph
	 * (issue #342).
	 */
	public static final class Assignment {

		private final String _person;

		private final List<String> _candidates;

		Assignment(String person, List<String> candidates) {
			_person = person;
			_candidates = candidates;
		}

		/** The person suggested for the face, the empty string when nobody is. */
		public String getPerson() {
			return _person;
		}

		/** The persons the face is guessed as, best first; the suggestion, if any, is the first. */
		public List<String> getCandidates() {
			return _candidates;
		}

		@Override
		public String toString() {
			return _person + " " + _candidates;
		}
	}

	/** What a face is compared against, see {@link Recognition#matcher(PeopleStore)}. */
	public static final class Match {

		/** What a space nobody is confirmed in matches against: nothing, ever. */
		public static final Match NONE =
			new Match(new float[0][], new int[0], new String[0], DEFAULT_THRESHOLD, DEFAULT_MARGIN);

		private final float[][] _embeddings;

		private final int[] _person;

		private final String[] _ids;

		private final double _threshold;

		private final double _margin;

		Match(float[][] embeddings, int[] person, String[] ids, double threshold, double margin) {
			_embeddings = embeddings;
			_person = person;
			_ids = ids;
			_threshold = threshold;
			_margin = margin;
		}

		/** Whether there is anybody at all to be recognised. */
		public boolean isEmpty() {
			return _embeddings.length == 0;
		}

		/**
		 * Who the given face most likely is, the empty string when nobody is likely enough.
		 *
		 * <p>
		 * One dot product per prototype — the prototypes and the query are normalised, so the dot
		 * product <em>is</em> the cosine similarity — and one number kept per person. No allocation
		 * but the query and the per-person maxima, both proportional to what is already in hand.
		 * </p>
		 */
		public String personOf(float[] embedding) {
			double[] best = maxima(embedding);
			if (best == null) {
				return "";
			}
			int winner = suggestion(best, null);
			return winner < 0 ? "" : _ids[winner];
		}

		/**
		 * The rule of the suggestion on the given per-person maxima: the position of the best person
		 * not excluded if it reaches {@link #threshold()} and leads the next person not excluded by
		 * {@link #margin()}, <code>-1</code> otherwise.
		 *
		 * @param excluded
		 *        By position in {@link #_ids}, the persons that do not take part at all;
		 *        <code>null</code> for nobody.
		 */
		private int suggestion(double[] best, boolean[] excluded) {
			int winner = -1;
			double first = Double.NEGATIVE_INFINITY;
			double second = Double.NEGATIVE_INFINITY;
			for (int n = 0; n < best.length; n++) {
				if (excluded != null && excluded[n]) {
					continue;
				}
				if (best[n] > first) {
					second = first;
					first = best[n];
					winner = n;
				} else if (best[n] > second) {
					second = best[n];
				}
			}
			if (winner < 0 || first < _threshold) {
				return -1;
			}
			if (second > Double.NEGATIVE_INFINITY && first - second < _margin) {
				// Two people the numbers cannot tell apart: no suggestion is better than a coin.
				return -1;
			}
			return winner;
		}

		/**
		 * Who the undecided faces of <em>one photograph</em> most likely are, judged together
		 * (issue #342): in one photograph every person is at most once.
		 *
		 * <p>
		 * The one entry point for everybody who has the faces of a photograph in hand — the
		 * suggestions of an album answer and the search alike — so that &quot;recognised as
		 * Anna&quot; means the same everywhere.
		 * </p>
		 *
		 * <ol>
		 * <li>The persons in <code>taken</code> — those confirmed on another face of the photograph —
		 * are neither suggested nor a candidate for any of these faces.</li>
		 * <li>The suggestions: of all faces not yet suggested anybody, every face whose best person
		 * not taken passes the rule of {@link #personOf(float[])} — the threshold, and the margin to
		 * its next person not taken — is a contender; the most similar (face, person) pair is
		 * assigned and the person counts as taken from then on. This repeats until no face is left
		 * whose best remaining person passes the rule, so a face that lost its best person to a more
		 * similar face is judged again without them.</li>
		 * <li>The candidates: a suggested face has its suggestion first. Every other pair of a face
		 * and a person nobody is suggested or confirmed as is handed out most similar first: the
		 * person becomes a candidate of the face unless the face already has <code>count</code> of
		 * them or the person is already a candidate of another face. So a person is a candidate of
		 * one face of the photograph only, the most similar one that still has room, and every face
		 * lists its candidates best first.</li>
		 * </ol>
		 *
		 * <p>
		 * Deterministic: ties are broken by the face's position in <code>undecided</code>, then by
		 * the person's. For a single face and nobody taken, the answer is exactly
		 * {@link #personOf(float[])} and {@link #candidatesOf(float[], Set, int)} without a
		 * rejection.
		 * </p>
		 *
		 * @param undecided
		 *        The embeddings of the faces of one photograph nobody decided anything about, in the
		 *        order of their numbers; an entry with nothing to compare gets nothing.
		 * @param taken
		 *        The persons confirmed on other faces of the same photograph, as the ids this matcher
		 *        answers (merges resolved); never <code>null</code>.
		 * @param count
		 *        How many candidates a face gets at most.
		 * @return One {@link Assignment} per face, in the order of <code>undecided</code>.
		 */
		public List<Assignment> assign(List<float[]> undecided, Set<String> taken, int count) {
			int faces = undecided.size();
			int persons = _ids.length;
			double[][] best = new double[faces][];
			for (int f = 0; f < faces; f++) {
				best[f] = maxima(undecided.get(f));
			}
			boolean[] confirmed = new boolean[persons];
			for (int p = 0; p < persons; p++) {
				confirmed[p] = taken.contains(_ids[p]);
			}

			// The suggestions: the most similar contender first, the losers judged again.
			boolean[] blocked = confirmed.clone();
			int[] suggested = new int[faces];
			Arrays.fill(suggested, -1);
			for (;;) {
				int winnerFace = -1;
				int winnerPerson = -1;
				for (int f = 0; f < faces; f++) {
					if (suggested[f] >= 0 || best[f] == null) {
						continue;
					}
					int p = suggestion(best[f], blocked);
					if (p < 0) {
						continue;
					}
					if (winnerFace < 0 || best[f][p] > best[winnerFace][winnerPerson]) {
						winnerFace = f;
						winnerPerson = p;
					}
				}
				if (winnerFace < 0) {
					break;
				}
				suggested[winnerFace] = winnerPerson;
				blocked[winnerPerson] = true;
			}

			// The candidates: the suggestion first, then every other pair most similar first.
			List<List<String>> candidates = new ArrayList<>(faces);
			boolean[] handed = blocked.clone();
			for (int f = 0; f < faces; f++) {
				List<String> list = new ArrayList<>(Math.max(count, 0));
				if (suggested[f] >= 0 && count > 0) {
					list.add(_ids[suggested[f]]);
				}
				candidates.add(list);
			}
			List<int[]> pairs = new ArrayList<>();
			for (int f = 0; f < faces; f++) {
				if (best[f] == null) {
					continue;
				}
				for (int p = 0; p < persons; p++) {
					if (!handed[p] && best[f][p] != Double.NEGATIVE_INFINITY) {
						pairs.add(new int[] { f, p });
					}
				}
			}
			pairs.sort((left, right) -> {
				int byValue = Double.compare(best[right[0]][right[1]], best[left[0]][left[1]]);
				if (byValue != 0) {
					return byValue;
				}
				int byFace = Integer.compare(left[0], right[0]);
				return byFace != 0 ? byFace : Integer.compare(left[1], right[1]);
			});
			for (int[] pair : pairs) {
				int f = pair[0];
				int p = pair[1];
				if (handed[p] || candidates.get(f).size() >= count) {
					continue;
				}
				candidates.get(f).add(_ids[p]);
				handed[p] = true;
			}

			List<Assignment> result = new ArrayList<>(faces);
			for (int f = 0; f < faces; f++) {
				result.add(new Assignment(suggested[f] < 0 ? "" : _ids[suggested[f]],
					Collections.unmodifiableList(candidates.get(f))));
			}
			return result;
		}

		/**
		 * {@link #assign(List, Set, int)} with the {@link Recognition#CANDIDATES usual number} of
		 * candidates.
		 */
		public List<Assignment> assign(List<float[]> undecided, Set<String> taken) {
			return assign(undecided, taken, CANDIDATES);
		}

		/**
		 * The persons the given face looks most like, best first, at most <code>count</code> of them
		 * (issue #340).
		 *
		 * <p>
		 * Guesses, not a suggestion: neither {@link #threshold()} nor {@link #margin()} applies, so
		 * the persons are answered however little alike they are and however close to each other.
		 * Where {@link #personOf(float[])} answers somebody, that person is the first of these,
		 * because both are read off the same per-person maxima. A person in <code>rejected</code>
		 * (the surviving ids, as {@link #personOf(float[])} answers them) is never answered; a person
		 * none of whose prototypes could be compared (another model's numbers) neither.
		 * </p>
		 *
		 * @param rejected
		 *        The persons this face was rejected for, never <code>null</code>.
		 * @return The person ids, distinct; empty where nobody can be compared.
		 */
		public List<String> candidatesOf(float[] embedding, Set<String> rejected, int count) {
			if (count <= 0) {
				return Collections.emptyList();
			}
			double[] best = maxima(embedding);
			if (best == null) {
				return Collections.emptyList();
			}
			List<String> result = new ArrayList<>(count);
			boolean[] taken = new boolean[best.length];
			while (result.size() < count) {
				int winner = -1;
				for (int n = 0; n < best.length; n++) {
					if (taken[n] || best[n] == Double.NEGATIVE_INFINITY || rejected.contains(_ids[n])) {
						continue;
					}
					if (winner < 0 || best[n] > best[winner]) {
						winner = n;
					}
				}
				if (winner < 0) {
					break;
				}
				taken[winner] = true;
				result.add(_ids[winner]);
			}
			return result;
		}

		/**
		 * The highest similarity of the given face to each person, by the person's position in
		 * {@link #_ids}; <code>null</code> where there is nothing to compare.
		 *
		 * <p>
		 * One dot product per prototype — the prototypes and the query are normalised, so the dot
		 * product <em>is</em> the cosine similarity — and one number kept per person. A person none of
		 * whose prototypes is of the query's length stays at negative infinity.
		 * </p>
		 */
		private double[] maxima(float[] embedding) {
			if (_embeddings.length == 0 || embedding == null || embedding.length == 0) {
				return null;
			}
			float[] query = normalised(embedding);
			if (query.length == 0) {
				return null;
			}
			double[] best = new double[_ids.length];
			Arrays.fill(best, Double.NEGATIVE_INFINITY);
			for (int n = 0; n < _embeddings.length; n++) {
				float[] prototype = _embeddings[n];
				if (prototype.length != query.length) {
					// Another model's numbers; nothing here compares them.
					continue;
				}
				double dot = 0;
				for (int d = 0; d < prototype.length; d++) {
					dot += ((double) prototype[d]) * query[d];
				}
				int person = _person[n];
				if (dot > best[person]) {
					best[person] = dot;
				}
			}
			return best;
		}
	}

	/** How many photographs were judged in this process, see {@link #judgements()}. */
	private static final AtomicLong JUDGEMENTS = new AtomicLong();

	/** How many photographs {@link #judge(Match, List, int)} judged in this process; for the tests. */
	public static long judgements() {
		return JUDGEMENTS.get();
	}

	/**
	 * One face of a photograph as the rule takes it, see {@link #judge(Match, List, int)}.
	 *
	 * @param state
	 *        What was decided about the face.
	 * @param person
	 *        The person it was decided as, merges resolved; the empty string for nobody.
	 * @param embedding
	 *        The numbers the detector described it with; <code>null</code> for a stored tag no
	 *        detection matched, which has none.
	 */
	public record Judged(FaceState state, String person, float[] embedding) {
		// A triple.
	}

	/**
	 * What the rule says about every face of <em>one photograph</em>: the one way the faces of a
	 * photograph are fed to {@link Match#assign(List, Set, int)} (issue #342), shared by the album
	 * answer ({@link FaceIndex}) and the face store ({@link FaceStore}, issue #341), so that the two
	 * cannot come to different suggestions.
	 *
	 * <p>
	 * A person confirmed on any face of the photograph — a stored tag no detection matched
	 * included — is taken: never suggested, never a candidate of another face. The undecided faces
	 * that have numbers share out the rest. A rejected face is not part of that sharing: it neither
	 * takes a person from an undecided face nor loses one to it, and gets the persons it looks most
	 * like without the one it was rejected for and without the persons confirmed in the photograph.
	 * A face called no face, a confirmed one and one without numbers get nothing.
	 * </p>
	 *
	 * @param count
	 *        How many candidates a face gets at most; <code>0</code> for the suggestions alone.
	 * @return Per face, in the order given, what it is answered: the suggestion (the empty string
	 *         for nobody) and the candidates; <code>null</code> for a face the rule says nothing
	 *         about. A rejected face is never suggested anybody.
	 */
	public static List<Assignment> judge(Match match, List<Judged> faces, int count) {
		JUDGEMENTS.incrementAndGet();
		Set<String> confirmed = new LinkedHashSet<>();
		for (Judged face : faces) {
			if (face.state() == FaceState.CONFIRMED && !face.person().isEmpty()) {
				confirmed.add(face.person());
			}
		}
		List<Assignment> result = new ArrayList<>(faces.size());
		List<Integer> open = new ArrayList<>();
		List<float[]> embeddings = new ArrayList<>();
		for (int n = 0; n < faces.size(); n++) {
			Judged face = faces.get(n);
			result.add(null);
			if (face.embedding() == null) {
				// A stored tag no detection matched: no embedding, no guess.
				continue;
			}
			if (face.state() == FaceState.REJECTED) {
				// Who this face is, nobody said; only whom it is not (issue #340).
				if (count > 0) {
					Set<String> excluded = new LinkedHashSet<>(confirmed);
					excluded.add(face.person());
					result.set(n, new Assignment("", match.candidatesOf(face.embedding(), excluded, count)));
				}
				continue;
			}
			if (face.state() != FaceState.UNDECIDED || !face.person().isEmpty()) {
				continue;
			}
			open.add(Integer.valueOf(n));
			embeddings.add(face.embedding());
		}
		if (open.isEmpty()) {
			return result;
		}
		List<Assignment> assignments = match.assign(embeddings, confirmed, count);
		for (int n = 0; n < open.size(); n++) {
			result.set(open.get(n).intValue(), assignments.get(n));
		}
		return result;
	}

	/** How similar a face must be to be suggested, see {@link #DEFAULT_THRESHOLD}. */
	public static double threshold() {
		return number(THRESHOLD_PROPERTY, DEFAULT_THRESHOLD);
	}

	/** How far the best person must lead the second one, see {@link #DEFAULT_MARGIN}. */
	public static double margin() {
		return number(MARGIN_PROPERTY, DEFAULT_MARGIN);
	}

	private static double number(String property, double fallback) {
		String value = System.getProperty(property);
		if (value == null || value.trim().isEmpty()) {
			return fallback;
		}
		try {
			return Double.parseDouble(value.trim());
		} catch (NumberFormatException ex) {
			LOG.warning("Ignoring the unreadable value '" + value + "' of '" + property + "'.");
			return fallback;
		}
	}

	/** The given embedding scaled to length one, so that a comparison is one dot product. */
	static float[] normalised(float[] embedding) {
		if (embedding == null || embedding.length == 0) {
			return new float[0];
		}
		double norm = 0;
		for (float value : embedding) {
			norm += ((double) value) * value;
		}
		if (norm <= 0) {
			return new float[0];
		}
		double scale = 1 / Math.sqrt(norm);
		float[] result = new float[embedding.length];
		for (int n = 0; n < embedding.length; n++) {
			result[n] = (float) (embedding[n] * scale);
		}
		return result;
	}
}
