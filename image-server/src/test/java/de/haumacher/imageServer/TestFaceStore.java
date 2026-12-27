/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.auth.UserStore;
import de.haumacher.imageServer.faces.FaceCache;
import de.haumacher.imageServer.faces.FaceDetection;
import de.haumacher.imageServer.faces.FaceIndex;
import de.haumacher.imageServer.faces.FaceStore;
import de.haumacher.imageServer.faces.PeopleStore;
import de.haumacher.imageServer.faces.Recognition;
import de.haumacher.imageServer.index.FaceVectors;
import de.haumacher.imageServer.index.SpaceIndex;
import de.haumacher.imageServer.shared.model.AlbumInfo;
import de.haumacher.imageServer.shared.model.FaceInfo;
import de.haumacher.imageServer.shared.model.FaceState;
import de.haumacher.imageServer.shared.model.FaceTag;
import de.haumacher.imageServer.shared.model.ImagePart;
import de.haumacher.imageServer.upload.HashCache;
import de.haumacher.msgbuf.json.JsonWriter;
import de.haumacher.msgbuf.server.io.WriterAdapter;
import java.io.File;
import java.io.IOException;
import java.io.Writer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.Statement;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.Deque;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Random;
import java.util.Set;
import java.util.TreeMap;
import java.util.stream.Stream;
import junit.framework.TestCase;

/**
 * The face store of issue #341: every detected face of a space and the person the recognition
 * suggests for it, kept in the index of the space and kept right when something changes.
 *
 * <p>
 * The library is written as the server writes it — the photographs, their <code>.hashes.json</code>,
 * the album's face cache and its <code>index.json</code> — with synthetic faces instead of a
 * detector, and handed to the recognition exactly where the server hands it in (the walk, a decision,
 * a move). What the store holds is compared with a recompute from scratch: a recognition in memory
 * alone that reads every album from its sidecars and answers it as a listing does.
 * </p>
 */
@SuppressWarnings("javadoc")
public class TestFaceStore extends TestCase {

	private static final int DIM = 32;

	private Path _root;

	private SpaceIndex _index;

	private FaceIndex _faces;

	private PeopleStore _people;

	private boolean _enabled = true;

	/** The library as the test wrote it: per album path its photographs, by name. */
	private final Map<String, Map<String, Photo>> _albums = new TreeMap<>();

	private int _photos;

	/** One photograph: what the detector "found" and what was decided. */
	private static final class Photo {

		final String _name;

		final byte[] _contents;

		final List<FaceCache.Face> _faces = new ArrayList<>();

		final List<FaceTag> _tags = new ArrayList<>();

		Photo(String name, int id) {
			_name = name;
			_contents = ("photograph " + id).getBytes(StandardCharsets.UTF_8);
		}
	}

	@Override
	protected void setUp() throws Exception {
		super.setUp();
		_root = Files.createTempDirectory("valbum-face-store");
		Files.createDirectories(_root.resolve(UserStore.DIRECTORY_NAME));
		FaceDetection.setDetector(preview -> new FaceDetection.Result(800, 600, Collections.emptyList()));
	}

	@Override
	protected void tearDown() throws Exception {
		close();
		System.clearProperty(Recognition.THRESHOLD_PROPERTY);
		FaceDetection.setDetector(null);
		if (_root != null) {
			try (Stream<Path> files = Files.walk(_root)) {
				files.sorted(Comparator.reverseOrder()).map(Path::toFile).forEach(File::delete);
			}
		}
		super.tearDown();
	}

	// --- The equality of the store with a recompute. ---

	/**
	 * After every step of any sequence of naming, taking back, renaming, rejecting, ignoring, merging
	 * and separating persons, moving, renaming and deleting albums and adding faces, the whole store
	 * equals a recompute from scratch once the background is done — without a pass over everything,
	 * but for a change of the merges. The album just edited is exact at once, without waiting for
	 * anything. Seeded; another seed with <code>-Dvalbum.faceStoreSeed=…</code>.
	 */
	public void testTheStoreEqualsARecomputeAfterEveryStep() throws Exception {
		Random random = new Random(Long.getLong("valbum.faceStoreSeed", 341));
		open();
		List<String> persons = new ArrayList<>();
		for (int n = 0; n < 12; n++) {
			persons.add(_people.create("Person " + n, "test").getId());
		}
		float[][] centres = new float[persons.size()][];
		for (int n = 0; n < centres.length; n++) {
			centres[n] = normalised(gauss(random));
		}
		// Three pairs of persons the numbers can hardly tell apart: faces in the margin.
		for (int n = 0; n < 6; n += 2) {
			centres[n + 1] = normalised(around(centres[n], 0.12, random));
		}
		for (int n = 0; n < 4; n++) {
			String album = "2024/Album " + n;
			for (int p = 0; p < 8; p++) {
				addPhoto(album, random, centres, persons);
			}
			write(album);
		}
		for (String album : _albums.keySet()) {
			recognition().refresh(folder(album));
		}
		store().settle();
		assertEquals("The first fill.", oracle(null), stored(null));

		Deque<byte[]> merges = new ArrayDeque<>();
		int counter = 0;
		for (int step = 0; step < 400; step++) {
			long passes = store().fullPasses();
			String album = pick(new ArrayList<>(_albums.keySet()), random);
			int op = random.nextInt(100);
			String edited = album;
			if (op < 22) {
				// Somebody confirms a face, mostly as whom it is.
				FaceCache.Face face = detection(album, random);
				if (face == null) {
					continue;
				}
				tag(album, face, random.nextInt(10) < 7 ? truePerson(face, centres, persons) : survivor(random),
					FaceState.CONFIRMED);
			} else if (op < 32) {
				// A decision taken back.
				Photo photo = tagged(album, random);
				if (photo == null) {
					continue;
				}
				photo._tags.remove(random.nextInt(photo._tags.size()));
				decided(album);
			} else if (op < 42) {
				// A confirmed face is somebody else.
				Photo photo = tagged(album, random);
				if (photo == null) {
					continue;
				}
				FaceTag tag = photo._tags.get(random.nextInt(photo._tags.size()));
				tag.setState(FaceState.CONFIRMED).setPerson(survivor(random));
				decided(album);
			} else if (op < 50) {
				FaceCache.Face face = detection(album, random);
				if (face == null) {
					continue;
				}
				tag(album, face, survivor(random), FaceState.REJECTED);
			} else if (op < 55) {
				FaceCache.Face face = detection(album, random);
				if (face == null) {
					continue;
				}
				tag(album, face, "", FaceState.NOT_A_FACE);
			} else if (op < 59) {
				// A name given where nothing was detected: a tag alone, which takes its person all
				// the same.
				Photo photo = pick(new ArrayList<>(_albums.get(album).values()), random);
				photo._tags.add(FaceTag.create().setX(0.1).setY(0.8).setW(0.05).setH(0.05).setPerson(survivor(random))
					.setState(FaceState.CONFIRMED));
				decided(album);
			} else if (op < 63) {
				List<PeopleStore.Entry> alive = _people.getPeople();
				if (alive.size() < 3) {
					continue;
				}
				PeopleStore.Entry into = pick(alive, random);
				PeopleStore.Entry from = pick(alive, random);
				if (into == from) {
					continue;
				}
				merges.push(Files.readAllBytes(_people.getFile()));
				_people.merge(into.getId(), from.getId());
				_faces.peopleChanged();
				edited = null;
			} else if (op < 66) {
				if (merges.isEmpty()) {
					continue;
				}
				// Separated again: the register as it was before the merge.
				Files.write(_people.getFile(), merges.pop());
				_people = new PeopleStore(_root);
				_faces.setPeople(_people);
				edited = null;
			} else if (op < 74) {
				// Moved or renamed.
				String target = (random.nextBoolean() ? "Archive/" : "2024/") + "Moved " + (counter++);
				Files.createDirectories(_root.resolve(target).getParent());
				Files.move(_root.resolve(album), _root.resolve(target));
				_albums.put(target, _albums.remove(album));
				recognition().treeChanged(_root.toFile(), true);
				edited = target;
			} else if (op < 78) {
				if (_albums.size() <= 2) {
					continue;
				}
				delete(_root.resolve(album));
				_albums.remove(album);
				recognition().treeChanged(_root.toFile(), true);
				edited = null;
			} else {
				// New faces found: in an album there is, or in a new one.
				if (random.nextInt(5) == 0) {
					album = "2025/New " + (counter++);
					edited = album;
				}
				for (int n = 1 + random.nextInt(3); n > 0; n--) {
					addPhoto(album, random, centres, persons);
				}
				write(album);
				recognition().observe(folder(album));
			}
			if (edited != null) {
				assertEquals("The album just edited is exact at once (step " + step + ").", oracle(edited), stored(edited));
			}
			store().settle();
			assertEquals("The whole store after step " + step + ".", oracle(null), stored(null));
			assertEquals("A decided face is never matched (step " + step + ").", 0,
				count("SELECT COUNT(*) FROM faces WHERE match <> '' AND (state <> 0 OR person <> '' OR NOT detected)"));
			if (edited != null) {
				assertEquals("No pass over everything but for a merge (step " + step + ").", passes, store().fullPasses());
			}
		}
	}

	// --- The radius. ---

	/**
	 * A face named elsewhere is felt by the faces within <code>threshold − margin</code> of it: one
	 * gains the person, one loses its match to the ambiguity, one exactly on the edge keeps what it
	 * had, and one beyond the edge is not even looked at.
	 */
	public void testANamingIsFeltWithinTheRadius() throws Exception {
		open();
		String anna = _people.create("Anna", "test").getId();
		String ben = _people.create("Ben", "test").getId();
		double t = Recognition.threshold();
		double m = Recognition.margin();
		Photo annaProto = photo("People", axis(2));
		annaProto._tags.add(tagOf(annaProto._faces.get(0), anna, FaceState.CONFIRMED));
		Photo benProto = photo("People", axis(1));
		benProto._tags.add(tagOf(benProto._faces.get(0), ben, FaceState.CONFIRMED));
		write("People");
		photo("Party", mix(t + 0.1, 0, 4));
		photo("Party", mix(t + 0.2 - m / 2, t + 0.2, 5));
		photo("Party", mix(t - m, t + 0.3, 6));
		photo("Party", mix(t - m - 0.05, t + 0.3, 7));
		write("Party");
		Photo newFace = photo("Later", axis(0));
		write("Later");
		walk();
		store().settle();
		assertEquals(List.of("", ben, ben, ben), matches("Party"));

		newFace._tags.add(tagOf(newFace._faces.get(0), anna, FaceState.CONFIRMED));
		decided("Later");
		store().settle();
		assertEquals("Gained, lost to the margin, kept on the edge, kept beyond it.", List.of(anna, "", ben, ben),
			matches("Party"));
		FaceStore.Naming naming = store().lastNaming();
		assertEquals(1, naming.queries());
		assertEquals("The face beyond the edge was not judged again: " + naming, 3, naming.photographs());

		// Taken back: everything as before.
		newFace._tags.clear();
		decided("Later");
		store().settle();
		assertEquals(List.of("", ben, ben, ben), matches("Party"));
		assertEquals(oracle(null), stored(null));
	}

	/** In one photograph every person is at most once, in the store too. */
	public void testAPersonIsMatchedOncePerPhotograph() throws Exception {
		open();
		String anna = _people.create("Anna", "test").getId();
		Photo proto = photo("People", axis(0));
		proto._tags.add(tagOf(proto._faces.get(0), anna, FaceState.CONFIRMED));
		write("People");
		Photo two = new Photo("two.jpg", _photos++);
		two._faces.add(face(0, mix(0.9, 0, 3)));
		two._faces.add(face(1, mix(0.8, 0, 4)));
		_albums.computeIfAbsent("Group", key -> new LinkedHashMap<>()).put(two._name, two);
		write("Group");
		walk();
		store().settle();
		assertEquals("The more similar face is Anna, the other nobody.", List.of(anna, ""), matches("Group"));

		two._tags.add(tagOf(two._faces.get(1), anna, FaceState.CONFIRMED));
		decided("Group");
		assertEquals("Anna confirmed on the other face: the first loses her at once.", List.of("", ""),
			matches("Group"));
	}

	// --- Put right by the next walk. ---

	/** The vector folder dropped (a kill before Lucene committed anything) is filled again from H2. */
	public void testAKillBeforeLuceneCommittedIsPutRight() throws Exception {
		open();
		String anna = library(new Random(1));
		long detected = count("SELECT COUNT(*) FROM faces WHERE embedding IS NOT NULL");
		assertEquals(detected, _index.faceVectors().size());
		close();
		delete(SpaceIndex.directoryOf(_root).resolve(FaceVectors.DIRECTORY_NAME));

		open();
		store().settle();
		assertEquals("Fed again from H2.", detected, _index.faceVectors().size());
		assertEquals(oracle(null), stored(null));
		// And a naming finds its faces again.
		confirmSomewhere(anna);
		store().settle();
		assertEquals(oracle(null), stored(null));
	}

	/** Lucene ahead of H2 (H2 lost its last commit): what H2 does not hold goes, what differs is fed again. */
	public void testLuceneAheadOfH2IsPutRight() throws Exception {
		open();
		library(new Random(2));
		long detected = count("SELECT COUNT(*) FROM faces WHERE embedding IS NOT NULL");
		String album = _albums.keySet().iterator().next();
		FaceVectors vectors = _index.faceVectors();
		vectors.write("Ghost", 4711, List.of(new FaceVectors.Entry(999_999, axis(3))));
		vectors.write(album, 4712, List.of(new FaceVectors.Entry(999_998, axis(4))));
		vectors.flush();
		close();

		open();
		store().settle();
		vectors = _index.faceVectors();
		assertEquals(0, vectors.marker("Ghost"));
		assertEquals(hashOf(album), vectors.marker(album));
		assertEquals(detected, vectors.size());
	}

	/** Another face model: every album loses its faces, and the walk reads them again. */
	public void testAnotherFaceModelEmptiesAndRefills() throws Exception {
		open();
		library(new Random(3));
		Map<String, String> before = stored(null);
		long rows = count("SELECT COUNT(*) FROM faces");
		assertTrue(rows > 0);
		assertTrue(_index.write(connection -> {
			try (Statement statement = connection.createStatement()) {
				statement.executeUpdate("UPDATE face_albums SET model = 'another model'");
			}
		}));
		_index.faceVectors().reset("another model");
		close();

		open();
		assertEquals("Emptied.", 0, count("SELECT COUNT(*) FROM faces"));
		walk();
		store().settle();
		assertEquals("Filled again.", rows, count("SELECT COUNT(*) FROM faces"));
		assertEquals(FaceDetection.MODEL, _index.faceVectors().stamp());
		assertEquals(count("SELECT COUNT(*) FROM faces WHERE embedding IS NOT NULL"), _index.faceVectors().size());
		assertEquals(before, stored(null));
	}

	/** Another threshold: every photograph is judged again. */
	public void testAnotherThresholdJudgesEverythingAgain() throws Exception {
		open();
		library(new Random(4));
		Map<String, String> before = stored(null);
		close();
		System.setProperty(Recognition.THRESHOLD_PROPERTY, "0.95");
		open();
		store().settle();
		Map<String, String> after = stored(null);
		assertEquals(oracle(null), after);
		assertFalse("A stricter threshold suggests less.", before.equals(after));
		assertEquals(1, store().fullPasses());
	}

	/**
	 * An index of the build before — the prototypes there, no faces — gains the store in place, and
	 * the walk fills it.
	 */
	public void testAnIndexOfTheBuildBeforeGainsTheStore() throws Exception {
		open();
		library(new Random(5));
		Map<String, String> expected = stored(null);
		long created = _index.created();
		close();
		try (SpaceIndex index = SpaceIndex.open(_root)) {
			assertTrue(index.write(connection -> {
				try (Statement statement = connection.createStatement()) {
					statement.execute("DROP TABLE face_photos");
					statement.execute("DROP TABLE faces");
					statement.execute("ALTER TABLE face_albums DROP COLUMN faces");
					statement.execute("DELETE FROM meta WHERE name IN ('" + FaceStore.RULES_KEY + "', '"
						+ FaceStore.ROWS_KEY + "')");
					// The build before #341: the prototypes and the status page.
					statement.execute("UPDATE meta SET val = '2' WHERE name = '" + SpaceIndex.MIGRATION_KEY + "'");
				}
			}));
		}
		delete(SpaceIndex.directoryOf(_root).resolve(FaceVectors.DIRECTORY_NAME));

		open();
		assertFalse("Not rebuilt.", _index.isFresh());
		assertEquals(created, _index.created());
		assertEquals(0, count("SELECT COUNT(*) FROM faces"));
		assertTrue("The prototypes are known.", recognition().size() > 0);
		int reads = recognition().reads();
		walk();
		assertEquals("Every album read again for its faces.", _albums.size(), recognition().reads() - reads);
		store().settle();
		assertEquals(expected, stored(null));
		assertEquals(count("SELECT COUNT(*) FROM faces WHERE embedding IS NOT NULL"), _index.faceVectors().size());

		// And a walk after that reads nothing.
		reads = recognition().reads();
		walk();
		assertEquals(reads, recognition().reads());
	}

	/**
	 * An index of slice 1 of issue #341 (step 3, faces without their photographs) gains the
	 * photographs in place: every album is read again once, and then answered from the store.
	 */
	public void testAnIndexOfSliceOneGainsThePhotographs() throws Exception {
		open();
		library(new Random(9));
		Map<String, String> expected = stored(null);
		close();
		try (SpaceIndex index = SpaceIndex.open(_root)) {
			assertTrue(index.write(connection -> {
				try (Statement statement = connection.createStatement()) {
					statement.execute("DROP TABLE face_photos");
					statement.execute("DELETE FROM meta WHERE name = '" + FaceStore.ROWS_KEY + "'");
					statement.execute("UPDATE meta SET val = '3' WHERE name = '" + SpaceIndex.MIGRATION_KEY + "'");
				}
			}));
		}

		open();
		assertEquals(0, count("SELECT COUNT(*) FROM face_photos"));
		assertEquals("Every album counts as not read.", 0, count("SELECT COUNT(*) FROM face_albums WHERE faces IS NOT NULL"));
		int reads = recognition().reads();
		walk();
		assertEquals(_albums.size(), recognition().reads() - reads);
		store().settle();
		assertEquals(expected, stored(null));
		assertEquals("Every photograph looked at.", _photos, count("SELECT COUNT(*) FROM face_photos"));
	}

	/**
	 * Albums that count as not read lose their vectors in the comparison with H2, and get them back
	 * with the next read, though not one of their faces changed: a naming reaches them again (issue
	 * #351: the marker alone was set, and no naming ever found the album's faces any more).
	 */
	public void testAnAlbumReadAgainUnchangedGetsItsVectorsBack() throws Exception {
		open();
		String anna = library(new Random(12));
		long detected = count("SELECT COUNT(*) FROM faces WHERE embedding IS NOT NULL");
		assertTrue(_index.write(connection -> {
			try (Statement statement = connection.createStatement()) {
				statement.executeUpdate("UPDATE face_albums SET faces = NULL");
			}
		}));
		close();

		open();
		store().settle();
		assertEquals("Not read, no vectors.", 0, _index.faceVectors().size());
		walk();
		store().settle();
		assertEquals("Read again, every vector is back.", detected, _index.faceVectors().size());
		confirmSomewhere(anna);
		store().settle();
		assertEquals(oracle(null), stored(null));
	}

	/**
	 * A new space knows its rule before the first face is stored, so that the first faces are no
	 * reason to judge everything again, during which no reader waits for a naming (issue #351).
	 */
	public void testANewSpaceKnowsItsRuleBeforeTheFirstFace() throws Exception {
		open();
		assertFalse("Known at once, not once the background ran.", meta(FaceStore.RULES_KEY).isEmpty());
		library(new Random(13));
		assertEquals(0, store().fullPasses());
	}

	/**
	 * A reader that does not wait, since everything is judged again, is told that the matches are not
	 * current: the album answer then judges its album itself (issue #351).
	 */
	public void testAReaderIsToldThatItDidNotWaitForANaming() throws Exception {
		open();
		String anna = library(new Random(14));
		assertTrue("Nothing pending.", store().awaitCurrent(FaceStore.AWAIT_MILLIS));
		java.util.concurrent.CountDownLatch started = new java.util.concurrent.CountDownLatch(1);
		java.util.concurrent.CountDownLatch release = new java.util.concurrent.CountDownLatch(1);
		store().onFullPass(() -> {
			started.countDown();
			try {
				release.await();
			} catch (InterruptedException ex) {
				Thread.currentThread().interrupt();
			}
		});
		try {
			store().judgeAllLater();
			assertTrue(started.await(10, java.util.concurrent.TimeUnit.SECONDS));
			confirmSomewhere(anna);
			assertFalse("The naming is still to be judged.", store().awaitCurrent(FaceStore.AWAIT_MILLIS));
		} finally {
			release.countDown();
			store().onFullPass(null);
		}
		store().settle();
		assertTrue(store().awaitCurrent(FaceStore.AWAIT_MILLIS));
		assertEquals(oracle(null), stored(null));
	}

	/**
	 * More albums than any cache in memory would keep: every album is answered from the store, byte
	 * for byte as judged from its caches, without a read of a face cache — before a restart and
	 * after it.
	 */
	public void testManyAlbumsAreAnsweredFromTheStoreAlone() throws Exception {
		Random random = new Random(10);
		open();
		List<String> persons = new ArrayList<>();
		for (int n = 0; n < 3; n++) {
			persons.add(_people.create("Person " + n, "test").getId());
		}
		float[][] centres = new float[persons.size()][];
		for (int n = 0; n < centres.length; n++) {
			centres[n] = normalised(gauss(random));
		}
		for (int n = 0; n < 600; n++) {
			String album = String.format("Many/%03d", n);
			addPhoto(album, random, centres, persons);
			write(album);
		}
		walk();
		store().settle();

		Map<String, String> judged = judgedAnswers();
		for (int round = 0; round < 2; round++) {
			int reads = _faces.cacheReads();
			for (String album : _albums.keySet()) {
				assertEquals(album, judged.get(album), TestSavedSearch.write(_faces.derive(sidecar(album), folder(album), _people)));
			}
			assertEquals("No face cache read (round " + round + ").", reads, _faces.cacheReads());
			close();
			open();
			store().settle();
		}
	}

	/** Every album answered as judged from its caches, by a recognition in memory alone. */
	private Map<String, String> judgedAnswers() throws Exception {
		FaceIndex memory = new FaceIndex(_root, true);
		Map<String, AlbumInfo> sidecars = new LinkedHashMap<>();
		for (String album : _albums.keySet()) {
			AlbumInfo info = sidecar(album);
			sidecars.put(album, info);
			memory.recognition().observe(folder(album), info);
		}
		Map<String, String> result = new TreeMap<>();
		for (Map.Entry<String, AlbumInfo> entry : sidecars.entrySet()) {
			result.put(entry.getKey(), TestSavedSearch.write(memory.derive(entry.getValue(), folder(entry.getKey()), _people)));
		}
		memory.shutdown();
		return result;
	}

	/**
	 * The work a change hands to the background is recorded in the very transaction that writes the
	 * change: committed with it, before the background ran; and gone once the background is done.
	 */
	public void testTheHandedOverWorkIsCommittedWithTheChange() throws Exception {
		open();
		String anna = library(new Random(11));
		String before = meta(FaceStore.PENDING_KEY);
		assertTrue("Nothing pending: " + before, before.isEmpty() || before.equals(FaceStore.DONE_FOR_TESTS));

		store().hold(true);
		confirmSomewhere(anna);
		String token = meta(FaceStore.PENDING_KEY);
		assertFalse("The token is committed with the decision: " + token,
			token.isEmpty() || token.equals(FaceStore.DONE_FOR_TESTS));
		assertTrue("And so is the decision.",
			count("SELECT COUNT(*) FROM faces WHERE state = 1 AND person = '" + anna + "'") > 0);
		store().hold(false);
		store().settle();
		assertEquals(FaceStore.DONE_FOR_TESTS, meta(FaceStore.PENDING_KEY));

		// An album with a confirmed face deleted: its removal carries the token.
		String album = null;
		for (String path : _albums.keySet()) {
			if (count("SELECT COUNT(*) FROM faces WHERE state = 1 AND album = '" + path + "'") > 0) {
				album = path;
			}
		}
		assertNotNull(album);
		store().hold(true);
		delete(_root.resolve(album));
		_albums.remove(album);
		recognition().treeChanged(_root.toFile(), true);
		token = meta(FaceStore.PENDING_KEY);
		assertFalse(token.isEmpty() || token.equals(FaceStore.DONE_FOR_TESTS));
		assertEquals(0, count("SELECT COUNT(*) FROM face_albums WHERE path = '" + album + "'"));
		store().hold(false);
		store().settle();
		assertEquals(FaceStore.DONE_FOR_TESTS, meta(FaceStore.PENDING_KEY));
		assertEquals(oracle(null), stored(null));
	}

	private String meta(String key) {
		return _index.read(connection -> {
			try (PreparedStatement select = connection.prepareStatement("SELECT val FROM meta WHERE name = ?")) {
				select.setString(1, key);
				try (ResultSet rows = select.executeQuery()) {
					return rows.next() ? rows.getString(1) : "";
				}
			}
		}, null);
	}

	/** What is read before a restart is read after it. */
	public void testAReopenedStoreReadsTheSame() throws Exception {
		open();
		library(new Random(6));
		Map<String, String> before = new TreeMap<>();
		for (String album : _albums.keySet()) {
			before.put(album, describe(store().facesOf(album)));
		}
		close();
		open();
		store().settle();
		for (String album : _albums.keySet()) {
			assertEquals(before.get(album), describe(store().facesOf(album)));
		}
		long writes = store().writes();
		walk();
		store().settle();
		assertEquals("Nothing differs, nothing is written.", writes, store().writes());
	}

	/** A space that looks for no faces keeps none. */
	public void testASpaceWithoutFacesKeepsNone() throws Exception {
		_enabled = false;
		open();
		String anna = _people.create("Anna", "test").getId();
		Photo proto = photo("People", axis(0));
		proto._tags.add(tagOf(proto._faces.get(0), anna, FaceState.CONFIRMED));
		write("People");
		photo("Party", mix(0.9, 0, 3));
		write("Party");
		for (String album : _albums.keySet()) {
			recognition().observe(folder(album));
		}
		recognition().observe(folder("People"), sidecar("People"));
		store().settle();
		assertEquals(0, count("SELECT COUNT(*) FROM faces"));
		assertFalse("No folder of face vectors.",
			Files.exists(SpaceIndex.directoryOf(_root).resolve(FaceVectors.DIRECTORY_NAME)));
	}

	/** A listing of an album nothing changed in writes nothing. */
	public void testAListingOfAnUnchangedAlbumWritesNothing() throws Exception {
		open();
		library(new Random(7));
		store().settle();
		long writes = store().writes();
		for (String album : _albums.keySet()) {
			File folder = folder(album);
			_faces.derive(sidecar(album), folder, _people);
			recognition().observe(folder, sidecar(album));
		}
		store().settle();
		assertEquals(writes, store().writes());
	}

	/**
	 * A listing of an album cut down for its caller (a member who sees less, an administrator looking
	 * as somebody else) is no description of the album: the store keeps what the album's files say.
	 */
	public void testAListingCutDownForItsCallerChangesNothing() throws Exception {
		open();
		library(new Random(8));
		// A decision just made: its album's stamp is one nobody checked, so a listing reads it again.
		for (int n = 0; n < 3; n++) {
			confirmSomewhere(_people.getPeople().get(n).getId());
		}
		store().settle();
		Map<String, String> before = stored(null);
		long rows = count("SELECT COUNT(*) FROM faces");
		int prototypes = recognition().size();
		long stored = count("SELECT COUNT(*) FROM face_prototypes");
		assertTrue(prototypes > 1);
		long writes = store().writes();
		for (String album : _albums.keySet()) {
			AlbumInfo whole = sidecar(album);
			AlbumInfo cut = AlbumInfo.create();
			for (ImagePart image : FaceIndex.imagesOf(whole)) {
				if (image.getTags().isEmpty()) {
					// The caller sees the photographs nobody is named in, and nothing else.
					cut.addPart(image);
				}
			}
			_faces.derive(cut, folder(album), _people);
			assertEquals("The prototypes of the photographs the caller does not see stay, at once.", prototypes,
				recognition().size());
			assertEquals(stored, count("SELECT COUNT(*) FROM face_prototypes"));
		}
		store().settle();
		assertEquals(before, stored(null));
		assertEquals(rows, count("SELECT COUNT(*) FROM faces"));
		assertEquals(prototypes, recognition().size());
		assertTrue("Only the album whose stamp nobody checked was read again.", store().writes() - writes <= 1);
	}

	// --- The read API of the slices to come. ---

	/** The photographs matched as a person, the persons matched in a scope, the faces of an album. */
	public void testTheReadsOfTheSearchAndTheAlbum() throws Exception {
		open();
		String anna = _people.create("Anna", "test").getId();
		String ben = _people.create("Ben", "test").getId();
		Photo a = photo("People", axis(0));
		a._tags.add(tagOf(a._faces.get(0), anna, FaceState.CONFIRMED));
		Photo b = photo("People", axis(1));
		b._tags.add(tagOf(b._faces.get(0), ben, FaceState.CONFIRMED));
		write("People");
		photo("2024/Trip", mix(0.9, 0, 3));
		photo("2024/Trip", mix(0, 0.9, 4));
		write("2024/Trip");
		photo("2025/Home", mix(0.9, 0, 5));
		write("2025/Home");
		walk();
		store().settle();

		Photo trip = _albums.get("2024/Trip").values().iterator().next();
		Photo home = _albums.get("2025/Home").values().iterator().next();
		assertEquals(List.of(new FaceStore.Photograph("2024/Trip", trip._name), new FaceStore.Photograph("2025/Home",
			home._name)), store().matched(List.of(anna)));
		assertEquals(3, store().matched(List.of(anna, ben)).size());
		assertEquals(Set.of(anna, ben), store().personsMatched(""));
		assertEquals(Set.of(anna, ben), store().personsMatched("2024"));
		assertEquals(Set.of(anna), store().personsMatched("2025/Home"));
		assertEquals(Set.of(), store().personsMatched("People"));
		assertEquals(Set.of(), store().personsMatched("202"));

		List<FaceStore.StoredFace> faces = store().facesOf("People");
		assertEquals(2, faces.size());
		assertEquals(FaceState.CONFIRMED, faces.get(0).face().state());
		assertEquals(anna, faces.get(0).face().person());
		assertEquals("", faces.get(0).match());
		assertEquals(DIM, faces.get(0).face().embedding().length);

		// Joined with the photographs of the search: the paths are spelled alike.
		assertTrue(_index.write(connection -> {
			for (String album : List.of("2024/Trip", "2025/Home")) {
				long id;
				try (PreparedStatement insert = connection.prepareStatement("INSERT INTO albums (path, folder_stamp, "
					+ "sidecar_stamp, record_stamp, waiting_epoch, closed, text_seq) VALUES (?, 0, 0, 0, -1, FALSE, 0)",
					Statement.RETURN_GENERATED_KEYS)) {
					insert.setString(1, album);
					insert.executeUpdate();
					try (ResultSet keys = insert.getGeneratedKeys()) {
						keys.next();
						id = keys.getLong(1);
					}
				}
				for (Photo photo : _albums.get(album).values()) {
					try (PreparedStatement insert = connection.prepareStatement("INSERT INTO photos (album, name, taken, "
						+ "rating, privacy, camera, video) VALUES (?, ?, 0, 0, 0, '', FALSE)")) {
						insert.setLong(1, id);
						insert.setString(2, photo._name);
						insert.executeUpdate();
					}
				}
			}
		}));
		long[] ids = store().matchedPhotoIds(List.of(anna));
		assertEquals(2, ids.length);
		assertEquals(Set.of(trip._name, home._name), Set.of(photoName(ids[0]), photoName(ids[1])));
	}

	// --- The library. ---

	private void open() {
		_index = SpaceIndex.open(_root);
		_faces = new FaceIndex(_root, _enabled, _index);
		_people = new PeopleStore(_root);
		_faces.setPeople(_people);
	}

	private void close() {
		if (_faces != null) {
			_faces.shutdown();
			_faces = null;
		}
		if (_index != null) {
			_index.close();
			_index = null;
		}
	}

	private Recognition recognition() {
		return _faces.recognition();
	}

	private FaceStore store() {
		return recognition().faceStore();
	}

	/** The start-up walk: every album whose stamp differs, or whose faces were never read. */
	private void walk() {
		for (String album : _albums.keySet()) {
			recognition().refresh(folder(album));
		}
	}

	private File folder(String album) {
		return _root.resolve(album).toFile();
	}

	/**
	 * A small library of three albums, a few persons confirmed, filled by the walk, its background
	 * done; answers a person.
	 */
	private String library(Random random) throws Exception {
		List<String> persons = new ArrayList<>();
		for (int n = 0; n < 4; n++) {
			persons.add(_people.create("Person " + n, "test").getId());
		}
		float[][] centres = new float[persons.size()][];
		for (int n = 0; n < centres.length; n++) {
			centres[n] = normalised(gauss(random));
		}
		for (int n = 0; n < 3; n++) {
			String album = "Album " + n;
			for (int p = 0; p < 6; p++) {
				addPhoto(album, random, centres, persons);
			}
			write(album);
		}
		walk();
		store().settle();
		assertEquals(oracle(null), stored(null));
		return persons.get(0);
	}

	/** Confirms the first undecided detection of the library as the given person. */
	private void confirmSomewhere(String person) throws Exception {
		for (Map.Entry<String, Map<String, Photo>> album : _albums.entrySet()) {
			for (Photo photo : album.getValue().values()) {
				if (!photo._faces.isEmpty() && photo._tags.isEmpty()) {
					photo._tags.add(tagOf(photo._faces.get(0), person, FaceState.CONFIRMED));
					decided(album.getKey());
					return;
				}
			}
		}
	}

	/** A photograph of one face with the given numbers, added to the given album (not written). */
	private Photo photo(String album, float[] embedding) {
		Map<String, Photo> photos = _albums.computeIfAbsent(album, key -> new LinkedHashMap<>());
		Photo photo = new Photo(String.format("IMG_%04d.jpg", _photos), _photos++);
		photo._faces.add(face(0, embedding));
		photos.put(photo._name, photo);
		return photo;
	}

	/** A photograph of one to three faces, mostly of a person, now and then confirmed as them. */
	private void addPhoto(String album, Random random, float[][] centres, List<String> persons) {
		Map<String, Photo> photos = _albums.computeIfAbsent(album, key -> new LinkedHashMap<>());
		Photo photo = new Photo(String.format("IMG_%04d.jpg", _photos), _photos++);
		int count = 1 + random.nextInt(3);
		for (int n = 0; n < count; n++) {
			float[] embedding;
			int person = -1;
			if (random.nextInt(10) < 7) {
				// Unevenly: the first persons are in most photographs.
				person = Math.min(centres.length - 1, (int) Math.abs(random.nextGaussian() * centres.length / 3));
				embedding = around(centres[person], 0.09, random);
			} else {
				embedding = gauss(random);
			}
			FaceCache.Face face = face(n, embedding);
			photo._faces.add(face);
			if (person >= 0 && random.nextInt(10) == 0) {
				photo._tags.add(tagOf(face, persons.get(person), FaceState.CONFIRMED));
			}
		}
		photos.put(photo._name, photo);
	}

	private static FaceCache.Face face(int n, float[] embedding) {
		return new FaceCache.Face(0.05 + 0.2 * n, 0.1, 0.15, 0.15, 0.99, embedding);
	}

	private static FaceTag tagOf(FaceCache.Face face, String person, FaceState state) {
		return FaceTag.create().setX(face.getX()).setY(face.getY()).setW(face.getW()).setH(face.getH())
			.setPerson(person).setState(state);
	}

	/** Decides about the given detection, replacing what was decided about it before. */
	private void tag(String album, FaceCache.Face face, String person, FaceState state) throws Exception {
		for (Photo photo : _albums.get(album).values()) {
			if (photo._faces.contains(face)) {
				photo._tags.removeIf(tag -> tag.getX() == face.getX() && tag.getY() == face.getY());
				photo._tags.add(tagOf(face, person, state));
			}
		}
		decided(album);
	}

	/** Writes the album and hands it in as <code>?action=tag-faces</code> does. */
	private void decided(String album) throws Exception {
		write(album);
		recognition().observe(folder(album), sidecar(album));
	}

	/** Writes the photographs, the hashes, the face cache and the decisions of the given album. */
	private void write(String album) throws IOException {
		Path folder = _root.resolve(album);
		Files.createDirectories(folder);
		HashCache hashes = new HashCache(folder.toFile());
		FaceCache cache = new FaceCache(folder.toFile());
		java.util.Set<String> present = new java.util.HashSet<>();
		AlbumInfo info = AlbumInfo.create();
		for (Photo photo : _albums.get(album).values()) {
			Path file = folder.resolve(photo._name);
			if (!Files.exists(file)) {
				Files.write(file, photo._contents);
			}
			String hash = HashCache.sha256(photo._contents);
			hashes.put(file.toFile(), hash);
			cache.put(hash, photo._faces);
			present.add(hash);
			List<FaceTag> tags = new ArrayList<>();
			for (FaceTag tag : photo._tags) {
				tags.add(FaceTag.create().setX(tag.getX()).setY(tag.getY()).setW(tag.getW()).setH(tag.getH())
					.setPerson(tag.getPerson()).setState(tag.getState()));
			}
			info.addPart(ImagePart.create().setName(photo._name).setTags(tags));
		}
		hashes.flush();
		cache.retain(present);
		cache.flush();
		try (Writer out = Files.newBufferedWriter(folder.resolve("index.json"), StandardCharsets.UTF_8);
				JsonWriter json = new JsonWriter(new WriterAdapter(out))) {
			info.writeTo(json);
		}
	}

	/** The decisions of the given album as its sidecar holds them. */
	private AlbumInfo sidecar(String album) throws IOException {
		try (java.io.Reader in = Files.newBufferedReader(_root.resolve(album).resolve("index.json"))) {
			return (AlbumInfo) de.haumacher.imageServer.shared.model.Resource
				.readResource(new de.haumacher.msgbuf.json.JsonReader(new de.haumacher.msgbuf.server.io.ReaderAdapter(in)));
		}
	}

	// --- What is expected, what is stored. ---

	/**
	 * The suggestions a recompute from scratch answers, by album, photograph and number: a
	 * recognition in memory alone reads every album from its sidecars, and every album is answered as
	 * a listing answers it.
	 *
	 * @param only
	 *        The one album to answer, <code>null</code> for all.
	 */
	private Map<String, String> oracle(String only) throws IOException {
		FaceIndex memory = new FaceIndex(_root, true);
		Map<String, AlbumInfo> sidecars = new LinkedHashMap<>();
		for (String album : _albums.keySet()) {
			AlbumInfo info = sidecar(album);
			sidecars.put(album, info);
			memory.recognition().observe(folder(album), info);
		}
		Map<String, String> result = new TreeMap<>();
		for (Map.Entry<String, AlbumInfo> entry : sidecars.entrySet()) {
			if (only != null && !only.equals(entry.getKey())) {
				continue;
			}
			AlbumInfo answered = memory.derive(entry.getValue(), folder(entry.getKey()), _people);
			for (ImagePart image : FaceIndex.imagesOf(answered)) {
				for (FaceInfo face : image.getFaces()) {
					if (face.getState() == FaceState.UNDECIDED && !face.isConfirmed() && !face.getPerson().isEmpty()) {
						result.put(entry.getKey() + "|" + image.getName() + "|" + face.getIndex(), face.getPerson());
					}
				}
			}
		}
		memory.shutdown();
		return result;
	}

	/** The matches the store holds, keyed like {@link #oracle(String)}. */
	private Map<String, String> stored(String only) {
		return _index.read(connection -> {
			Map<String, String> result = new TreeMap<>();
			try (Statement statement = connection.createStatement();
					ResultSet rows = statement.executeQuery("SELECT album, name, n, match FROM faces WHERE match <> ''")) {
				while (rows.next()) {
					if (only == null || only.equals(rows.getString(1))) {
						result.put(rows.getString(1) + "|" + rows.getString(2) + "|" + rows.getInt(3), rows.getString(4));
					}
				}
			}
			return result;
		}, null);
	}

	/** The match of every face of the given album, by photograph and number. */
	private List<String> matches(String album) {
		List<String> result = new ArrayList<>();
		for (FaceStore.StoredFace face : store().facesOf(album)) {
			result.add(face.match());
		}
		return result;
	}

	private static String describe(List<FaceStore.StoredFace> faces) {
		StringBuilder result = new StringBuilder();
		for (FaceStore.StoredFace face : faces) {
			FaceStore.Row row = face.face();
			result.append(face.id()).append(' ').append(row.name()).append(' ').append(row.n()).append(' ')
				.append(row.x()).append(' ').append(row.y()).append(' ').append(row.w()).append(' ').append(row.h())
				.append(' ').append(row.state()).append(' ').append(row.person()).append(' ').append(row.cluster())
				.append(' ').append(row.detected()).append(' ').append(java.util.Arrays.toString(row.embedding()))
				.append(' ').append(face.match()).append('\n');
		}
		return result.toString();
	}

	private long count(String sql) {
		return _index.read(connection -> {
			try (Statement statement = connection.createStatement(); ResultSet rows = statement.executeQuery(sql)) {
				rows.next();
				return Long.valueOf(rows.getLong(1));
			}
		}, Long.valueOf(-1)).longValue();
	}

	private long hashOf(String album) {
		return _index.read(connection -> {
			try (PreparedStatement select = connection.prepareStatement("SELECT faces FROM face_albums WHERE path = ?")) {
				select.setString(1, album);
				try (ResultSet rows = select.executeQuery()) {
					rows.next();
					return Long.valueOf(rows.getLong(1));
				}
			}
		}, Long.valueOf(-1)).longValue();
	}

	private String photoName(long id) {
		return _index.read(connection -> {
			try (PreparedStatement select = connection.prepareStatement("SELECT name FROM photos WHERE id = ?")) {
				select.setLong(1, id);
				try (ResultSet rows = select.executeQuery()) {
					rows.next();
					return rows.getString(1);
				}
			}
		}, null);
	}

	// --- Choosing. ---

	private static <T> T pick(List<T> list, Random random) {
		return list.get(random.nextInt(list.size()));
	}

	private String survivor(Random random) {
		return pick(_people.getPeople(), random).getId();
	}

	/** A detection of the given album, at random; <code>null</code> where it has none. */
	private FaceCache.Face detection(String album, Random random) {
		List<FaceCache.Face> all = new ArrayList<>();
		for (Photo photo : _albums.get(album).values()) {
			all.addAll(photo._faces);
		}
		return all.isEmpty() ? null : pick(all, random);
	}

	/** A photograph of the given album that carries a decision, at random; <code>null</code> for none. */
	private Photo tagged(String album, Random random) {
		List<Photo> all = new ArrayList<>();
		for (Photo photo : _albums.get(album).values()) {
			if (!photo._tags.isEmpty()) {
				all.add(photo);
			}
		}
		return all.isEmpty() ? null : pick(all, random);
	}

	/** The person whose centre the given face is nearest to, as their id resolves today. */
	private String truePerson(FaceCache.Face face, float[][] centres, List<String> persons) {
		int best = 0;
		double bestDot = Double.NEGATIVE_INFINITY;
		float[] embedding = normalised(face.getEmbedding());
		for (int n = 0; n < centres.length; n++) {
			double dot = 0;
			for (int d = 0; d < DIM; d++) {
				dot += embedding[d] * centres[n][d];
			}
			if (dot > bestDot) {
				bestDot = dot;
				best = n;
			}
		}
		PeopleStore.Entry entry = _people.resolve(persons.get(best));
		return entry == null ? persons.get(best) : entry.getId();
	}

	// --- Numbers. ---

	private static float[] gauss(Random random) {
		float[] result = new float[DIM];
		for (int n = 0; n < DIM; n++) {
			result[n] = (float) random.nextGaussian();
		}
		return result;
	}

	private static float[] around(float[] centre, double noise, Random random) {
		float[] result = new float[DIM];
		for (int n = 0; n < DIM; n++) {
			result[n] = (float) (centre[n] + noise * random.nextGaussian());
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

	private static float[] axis(int n) {
		float[] result = new float[DIM];
		result[n] = 1;
		return result;
	}

	/**
	 * A unit vector with the given cosine to axis 0, the given cosine to axis 1, and the rest along
	 * an axis of its own.
	 */
	private static float[] mix(double first, double second, int own) {
		float[] result = new float[DIM];
		result[0] = (float) first;
		result[1] = (float) second;
		result[own] = (float) Math.sqrt(1 - first * first - second * second);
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
