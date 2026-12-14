/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import static de.haumacher.imageServer.TestSavedSearch.and;
import static de.haumacher.imageServer.TestSavedSearch.person;
import static de.haumacher.imageServer.TestSavedSearch.write;

import de.haumacher.imageServer.TestImageServletPut.FakeResponse;
import de.haumacher.imageServer.auth.Clearances;
import de.haumacher.imageServer.auth.Roles;
import de.haumacher.imageServer.auth.UserStore;
import de.haumacher.imageServer.auth.UserStore.Device;
import de.haumacher.imageServer.auth.UserStore.User;
import de.haumacher.imageServer.faces.FaceDetection;
import de.haumacher.imageServer.shared.model.AlbumInfo;
import de.haumacher.imageServer.shared.model.AlbumKind;
import de.haumacher.imageServer.shared.model.AlbumPart;
import de.haumacher.imageServer.shared.model.ImagePart;
import de.haumacher.imageServer.shared.model.Person;
import de.haumacher.imageServer.shared.model.Resource;
import de.haumacher.imageServer.shared.model.SearchNot;
import de.haumacher.imageServer.shared.model.SearchOptions;
import de.haumacher.imageServer.shared.model.SearchQuery;
import de.haumacher.imageServer.shared.model.ShareLinkCreated;
import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Set;
import java.util.TreeSet;

/**
 * The search for a person finds the photographs in which a face is recognised as them, as it finds
 * those in which one is confirmed, see issue #341 (slice 2).
 *
 * <p>
 * Driven with the synthetic faces of {@link TestFacePrototypes}: "A" twice 0.95 alike, "B" and
 * "C" nobody like them; and two photographs of their own — <code>duo.jpg</code>, an "A" and a
 * "B" side by side, and <code>c-again.jpg</code>, a second "C". No step of the background is called:
 * a search issued after a naming returned finds what the naming changed by itself.
 * </p>
 */
@SuppressWarnings("javadoc")
public class TestSearchRecognised extends FacesTestCase {

	private static final String SECOND = "2024-06-01 Second";

	private static final String AGAIN = "2024-07-01 Again";

	private static final String HIDDEN = "2024-08-01 Hidden";

	private static final String DUO = "duo.jpg";

	private static final String C_AGAIN = "c-again.jpg";

	private static final String DAVE_TOKEN = "dave-token";

	private static final int DIMENSIONS = 128;

	@Override
	protected void setUp() throws Exception {
		super.setUp();
		FaceDetection.setDetector(preview -> {
			String name = preview.getName();
			if (name.startsWith(PreviewCache.PREVIEW_PREFIX)) {
				name = name.substring(PreviewCache.PREVIEW_PREFIX.length());
			}
			if (DUO.equals(name)) {
				return new FaceDetection.Result(800, 600, List.of(
					new FaceDetection.Detected(50, 200, 200, 200, 0.99, embeddingOf(A_TWO)),
					new FaceDetection.Detected(500, 200, 200, 200, 0.99, embeddingOf(B))));
			}
			return new FaceDetection.Result(800, 600,
				List.of(new FaceDetection.Detected(300, 200, 200, 200, 0.99, embeddingOf(name))));
		});
	}

	@Override
	protected void extraUsers(UserStore store) {
		// A member who does not see what is private.
		User dave = new User("dave", Roles.VIEW, "", Instant.now().toString(), Clearances.NON_PRIVATE, true);
		dave.addDevice(new Device("dave's device", UserStore.hash(DAVE_TOKEN), Instant.now().toString()));
		store.addUser(dave);
	}

	/** Anna named in the first album only: the search finds her where she is recognised too. */
	public void testARecognisedPhotoIsFoundLikeAConfirmedOne() throws Exception {
		createSpace(A_ONE, B);
		addAlbum(SECOND, A_TWO);
		index();
		Person anna = created("Anna");
		assertEquals(List.of(), search(and(person(anna.getId()))));

		tag(ALBUM, A_ONE, anna, "CONFIRMED");
		assertEquals("Confirmed and recognised, right after the naming returned.",
			List.of(ALBUM + "/" + A_ONE, SECOND + "/" + A_TWO), search(and(person(anna.getId()))));

		assertEquals("Not Anna: neither the confirmed nor the recognised photograph.", List.of(ALBUM + "/" + B),
			search(and(SearchNot.create().setCriterion(person(anna.getId())))));

		// The name taken back: the next search knows it.
		tag(ALBUM, A_ONE, anna, "UNDECIDED", "");
		assertEquals(List.of(), search(and(person(anna.getId()))));
	}

	/**
	 * A search never waits for a pass over every photograph: while one is held, a search answers at
	 * once with the matches of the moment. A search after a naming waits for it and finds.
	 */
	public void testASearchNeverWaitsForAPassOverEverything() throws Exception {
		createSpace(A_ONE, B);
		addAlbum(SECOND, A_TWO);
		index();
		Person anna = created("Anna");
		tag(ALBUM, A_ONE, anna, "CONFIRMED");
		de.haumacher.imageServer.faces.FaceStore store = _servlet.faces().recognition().faceStore();
		store.settle();

		java.util.concurrent.CountDownLatch started = new java.util.concurrent.CountDownLatch(1);
		java.util.concurrent.CountDownLatch release = new java.util.concurrent.CountDownLatch(1);
		store.onFullPass(() -> {
			started.countDown();
			try {
				release.await();
			} catch (InterruptedException ex) {
				Thread.currentThread().interrupt();
			}
		});
		try {
			store.judgeAllLater();
			assertTrue(started.await(10, java.util.concurrent.TimeUnit.SECONDS));
			long start = System.nanoTime();
			assertEquals("The matches of the moment.", List.of(ALBUM + "/" + A_ONE, SECOND + "/" + A_TWO),
				search(and(person(anna.getId()))));
			long millis = (System.nanoTime() - start) / 1_000_000;
			assertTrue("Answered at once, not after the wait of " + ImageServlet.class.getSimpleName() + ": " + millis
				+ " ms", millis < de.haumacher.imageServer.faces.FaceStore.AWAIT_MILLIS / 2);
		} finally {
			release.countDown();
			store.onFullPass(null);
		}
		store.settle();

		// A naming is waited for: the very next search finds what it changed.
		Person ben = created("Ben");
		tag(SECOND, A_TWO, ben, "CONFIRMED");
		tag(ALBUM, A_ONE, ben, "CONFIRMED");
		assertEquals(List.of(ALBUM + "/" + A_ONE, SECOND + "/" + A_TWO), search(and(person(ben.getId()))));
	}

	/**
	 * A person merged into another is found by every id that names the survivor — the survivor's
	 * and the merged-away one — with the confirmed and the recognised photographs; offered once,
	 * under the survivor's name. Renamed, still found; separated again (the register as it was before
	 * the merge), each is found as before.
	 */
	public void testAMergedPersonIsFoundByEveryId() throws Exception {
		createSpace(A_ONE, B);
		addAlbum(SECOND, A_TWO);
		index();
		Person anna = created("Anna");
		Person bob = created("Bob");
		tag(ALBUM, A_ONE, anna, "CONFIRMED");
		List<String> both = List.of(ALBUM + "/" + A_ONE, SECOND + "/" + A_TWO);
		assertEquals(both, search(and(person(anna.getId()))));
		byte[] separate = Files.readAllBytes(_servlet.people().getFile());

		FakeResponse merged = post("/", "merge-persons",
			"{\"into\":\"" + bob.getId() + "\",\"from\":\"" + anna.getId() + "\"}", _adminToken);
		assertEquals(merged.body(), 200, merged.status());
		assertEquals("The survivor.", both, search(and(person(bob.getId()))));
		assertEquals("The merged-away id.", both, search(and(person(anna.getId()))));
		assertEquals(List.of(ALBUM + "/" + B), search(and(SearchNot.create().setCriterion(person(bob.getId())))));
		assertEquals("Offered once, as the survivor.", List.of("Bob"), offeredNames("/", _adminToken));

		FakeResponse renamed = post("/", "rename-person",
			"{\"id\":\"" + bob.getId() + "\",\"name\":\"Robert\"}", _adminToken);
		assertEquals(renamed.body(), 200, renamed.status());
		assertEquals(both, search(and(person(bob.getId()))));
		assertEquals(List.of("Robert"), offeredNames("/", _adminToken));

		// Separated again: the register as it was.
		Files.write(_servlet.people().getFile(), separate);
		restart();
		// The confirmed photograph at once; the recognised one once every match is judged again
		// (the old matches, made while Anna was Bob, answer meanwhile, as decided).
		assertTrue(search(and(person(anna.getId()))).contains(ALBUM + "/" + A_ONE));
		_servlet.faces().recognition().faceStore().settle();
		assertEquals(both, search(and(person(anna.getId()))));
		assertEquals(List.of(), search(and(person(bob.getId()))));
		assertEquals(List.of("Anna"), offeredNames("/", _adminToken));
	}

	/**
	 * The rule the merge broke once (issue #341): the store's matches are only ever added to the
	 * confirmed photographs. A store that cannot answer leaves the confirmed photographs found, for
	 * a person of one id and one of several.
	 */
	public void testTheStoreOnlyEverAddsToTheConfirmed() throws Exception {
		createSpace(A_ONE, B);
		addAlbum(SECOND, A_TWO);
		index();
		Person anna = created("Anna");
		Person bob = created("Bob");
		tag(ALBUM, A_ONE, anna, "CONFIRMED");
		tag(ALBUM, B, bob, "CONFIRMED");
		assertTrue(_servlet.spaceIndex().write(connection -> {
			try (java.sql.Statement statement = connection.createStatement()) {
				statement.execute("ALTER TABLE faces RENAME TO faces_gone");
			}
		}));
		try {
			assertEquals(List.of(ALBUM + "/" + A_ONE), search(and(person(anna.getId()))));
			FakeResponse merged = post("/", "merge-persons",
				"{\"into\":\"" + bob.getId() + "\",\"from\":\"" + anna.getId() + "\"}", _adminToken);
			assertEquals(merged.body(), 200, merged.status());
			assertEquals(List.of(ALBUM + "/" + A_ONE, ALBUM + "/" + B), search(and(person(bob.getId()))));
		} finally {
			assertTrue(_servlet.spaceIndex().write(connection -> {
				try (java.sql.Statement statement = connection.createStatement()) {
					statement.execute("ALTER TABLE faces_gone RENAME TO faces");
				}
			}));
		}
	}

	private List<String> offeredNames(String path, String token) throws Exception {
		FakeResponse response = get(path, ImageServlet.SEARCH_OPTIONS_TYPE, token);
		assertEquals(response.body(), 200, response.status());
		List<String> result = new ArrayList<>();
		for (Person person : SearchOptions.readSearchOptions(reader(response.body())).getPersons()) {
			result.add(person.getName());
		}
		return result;
	}

	/** A face as like one person as another is found for neither. */
	public void testAFaceWithinTheMarginIsFoundForNobody() throws Exception {
		createSpace(A_ONE);
		addAlbum(AGAIN, A_ONE);
		addAlbum(SECOND, A_TWO);
		index();
		Person anna = created("Anna");
		Person annie = created("Annie");
		tag(ALBUM, A_ONE, anna, "CONFIRMED");
		tag(AGAIN, A_ONE, annie, "CONFIRMED");
		assertEquals(List.of(ALBUM + "/" + A_ONE), search(and(person(anna.getId()))));
		assertEquals(List.of(AGAIN + "/" + A_ONE), search(and(person(annie.getId()))));
	}

	/** Anna confirmed and Ben recognised in one photograph: "all of them" finds it. */
	public void testAllOfTwoPersonsConfirmedAndRecognised() throws Exception {
		createSpace(A_ONE, B);
		addPhotograph(SECOND, DUO, B);
		index();
		Person anna = created("Anna");
		Person ben = created("Ben");
		tag(SECOND, DUO, anna, "CONFIRMED");
		assertEquals("Ben is nobody yet.", List.of(), search(and(person(anna.getId()), person(ben.getId()))));

		// One more naming elsewhere changes the next search.
		tag(ALBUM, B, ben, "CONFIRMED");
		assertEquals(List.of(SECOND + "/" + DUO), search(and(person(anna.getId()), person(ben.getId()))));
	}

	/** A face rejected for Anna, and one somebody said is no face, are not found as her. */
	public void testRejectedAndIgnoredFacesAreNotFound() throws Exception {
		createSpace(A_ONE);
		addAlbum(SECOND, A_TWO);
		addPhotograph(AGAIN, DUO, B);
		index();
		Person anna = created("Anna");
		tag(ALBUM, A_ONE, anna, "CONFIRMED");
		assertEquals(List.of(ALBUM + "/" + A_ONE, SECOND + "/" + A_TWO, AGAIN + "/" + DUO),
			search(and(person(anna.getId()))));

		tag(SECOND, A_TWO, anna, "REJECTED");
		post("/" + AGAIN + "/", "tag-faces", "{\"faces\":[" + assignment(DUO, 0, "", "NOT_A_FACE") + "]}", _adminToken);
		assertEquals(List.of(ALBUM + "/" + A_ONE), search(and(person(anna.getId()))));
	}

	/** Where the space looks for no faces, a person is found where confirmed, as before. */
	public void testASpaceWithoutFacesFindsTheConfirmed() throws Exception {
		createSpace(A_ONE);
		addAlbum(SECOND, A_TWO);
		index();
		Person anna = created("Anna");
		tag(ALBUM, A_ONE, anna, "CONFIRMED");
		assertEquals(2, search(and(person(anna.getId()))).size());

		_servlet.faces().setEnabled(false);
		assertEquals(List.of(ALBUM + "/" + A_ONE), search(and(person(anna.getId()))));
	}

	/**
	 * The options offer a person recognised in the scope and nowhere confirmed there, and not one
	 * recognised only where the caller may not look.
	 */
	public void testTheOptionsOfferWhoIsRecognisedWhereTheCallerLooks() throws Exception {
		createSpace(A_ONE);
		addAlbum(SECOND, A_TWO);
		addAlbum(HIDDEN, C);
		addPhotograph(HIDDEN, C_AGAIN, C);
		Files.writeString(_base.resolve(HIDDEN).resolve("index.json"), "[\"AlbumInfo\",{\"parts\":["
			+ "[\"ImagePart\",{\"name\":\"" + C + "\",\"width\":4,\"height\":3,\"privacy\":2}],"
			+ "[\"ImagePart\",{\"name\":\"" + C_AGAIN + "\",\"width\":4,\"height\":3,\"privacy\":2}]]}]",
			StandardCharsets.UTF_8);
		index();
		Person anna = created("Anna");
		Person carl = created("Carl");
		tag(ALBUM, A_ONE, anna, "CONFIRMED");
		tag(HIDDEN, C, carl, "CONFIRMED");

		assertEquals("Anna is only recognised in the second album.", Set.of("Anna"),
			offered("/" + SECOND + "/", _adminToken));
		assertEquals(Set.of("Anna", "Carl"), offered("/", _adminToken));
		assertEquals("Carl is confirmed and recognised only where Dave may not look.", Set.of("Anna"),
			offered("/", DAVE_TOKEN));
	}

	/** A saved search finds the recognised photographs, and so does a share link on it. */
	public void testASavedSearchAndALinkOnItFindTheRecognised() throws Exception {
		createSpace(A_ONE, B);
		addAlbum(SECOND, A_TWO);
		index();
		Person anna = created("Anna");
		tag(ALBUM, A_ONE, anna, "CONFIRMED");
		AlbumInfo saved = AlbumInfo.create().setKind(AlbumKind.SEARCH).setTitle("Anna").setQuery(and(person(anna.getId())));
		FakeResponse created = put("/Anna", write(saved), _adminToken);
		assertEquals(created.body(), 200, created.status());
		assertEquals(List.of(ALBUM + "/" + A_ONE, SECOND + "/" + A_TWO), names(album("/Anna/", _adminToken)));

		FakeResponse shared = post("/Anna/", "share", "{\"label\":\"Look\",\"expires\":\"\",\"maxPrivacy\":0,"
			+ "\"minRating\":0,\"rights\":[{\"name\":\"view\"}]}", _adminToken);
		assertEquals(shared.body(), 200, shared.status());
		String link = ShareLinkCreated.readShareLinkCreated(reader(shared.body())).getToken();
		assertEquals("The link finds the same photographs.", List.of(ALBUM + "/" + A_ONE, SECOND + "/" + A_TWO),
			names(album("/", link)));
	}

	/**
	 * The search and the face store are filled by different walks: a photograph the search does not
	 * know yet is not found, one the face store does not know yet by its confirmed faces alone.
	 */
	public void testWhatEitherWalkHasNotReadYet() throws Exception {
		createSpace(A_ONE);
		index();
		Person anna = created("Anna");
		tag(ALBUM, A_ONE, anna, "CONFIRMED");
		assertEquals(List.of(ALBUM + "/" + A_ONE), search(and(person(anna.getId()))));

		// The faces of a new album are in the store, its photograph is not in the search (yet).
		File late = addAlbum(SECOND, A_TWO);
		_servlet.faces().indexFolder(late, false);
		assertEquals(List.of(ALBUM + "/" + A_ONE, SECOND + "/" + A_TWO), search(and(person(anna.getId()))));
		_servlet.searchIndex().setSyncOnRequest(Boolean.FALSE);
		assertTrue(_servlet.spaceIndex().write(connection -> {
			try (java.sql.PreparedStatement delete = connection.prepareStatement(
				"DELETE FROM photos WHERE name = ? AND album IN (SELECT id FROM albums WHERE path = ?)")) {
				delete.setString(1, A_TWO);
				delete.setString(2, SECOND);
				assertEquals(1, delete.executeUpdate());
			}
		}));
		assertEquals("Not known to the search: not found.", List.of(ALBUM + "/" + A_ONE),
			search(and(person(anna.getId()))));
		_servlet.searchIndex().setSyncOnRequest(null);

		// The store forgets the faces: the confirmed photograph is found all the same.
		assertTrue(_servlet.spaceIndex().write(connection -> {
			try (java.sql.Statement statement = connection.createStatement()) {
				statement.executeUpdate("DELETE FROM faces");
			}
		}));
		assertEquals(List.of(ALBUM + "/" + A_ONE), search(and(person(anna.getId()))));
	}

	// --- Helpers. ---

	/** Copies the given portrait under another name, with other contents, so that it is a photograph of its own. */
	private void addPhotograph(String album, String name, String portrait) throws Exception {
		Path folder = _base.resolve(album);
		Files.createDirectories(folder);
		byte[] bytes = Files.readAllBytes(new File(PORTRAITS, portrait).toPath());
		byte[] other = Arrays.copyOf(bytes, bytes.length + name.length());
		System.arraycopy(name.getBytes(StandardCharsets.UTF_8), 0, other, bytes.length, name.length());
		Files.write(folder.resolve(name), other);
	}

	private List<String> search(SearchQuery query) throws Exception {
		FakeResponse response = post("/", ImageServlet.SEARCH_ACTION, write(query), _adminToken);
		assertEquals(response.body(), 200, response.status());
		Resource resource = Resource.readResource(reader(response.body()));
		List<String> result = names((AlbumInfo) resource);
		result.sort(null);
		return result;
	}

	private Set<String> offered(String path, String token) throws Exception {
		FakeResponse response = get(path, ImageServlet.SEARCH_OPTIONS_TYPE, token);
		assertEquals(response.body(), 200, response.status());
		Set<String> result = new TreeSet<>();
		for (Person person : SearchOptions.readSearchOptions(reader(response.body())).getPersons()) {
			result.add(person.getName());
		}
		return result;
	}

	private static List<String> names(AlbumInfo album) {
		List<String> result = new ArrayList<>();
		for (AlbumPart part : album.getParts()) {
			if (part instanceof ImagePart) {
				result.add(((ImagePart) part).getName());
			}
		}
		result.sort(null);
		return result;
	}

	private Person created(String name) throws Exception {
		FakeResponse response = post("/", "create-person", "{\"name\":\"" + name + "\"}", _adminToken);
		assertEquals(response.body(), 200, response.status());
		return Person.readPerson(reader(response.body()));
	}

	private void tag(String folder, String image, Person person, String state) throws Exception {
		tag(folder, image, person, state, person.getId());
	}

	private void tag(String folder, String image, Person person, String state, String id) throws Exception {
		FakeResponse response = post("/" + folder + "/", "tag-faces",
			"{\"faces\":[" + assignment(image, 0, id, state) + "]}", _adminToken);
		assertEquals(response.body(), 200, response.status());
	}

	private static String assignment(String image, int face, String person, String state) {
		return "{\"image\":\"" + image + "\",\"face\":" + face + ",\"person\":\"" + person + "\",\"state\":\"" + state
			+ "\"}";
	}

	/** "A" twice 0.95 alike, "B" and "C" nobody like them. */
	private static float[] embeddingOf(String name) {
		float[] result = new float[DIMENSIONS];
		if (A_ONE.equals(name)) {
			result[0] = 1;
		} else if (A_TWO.equals(name)) {
			result[0] = 0.95f;
			result[1] = (float) Math.sqrt(1 - 0.95 * 0.95);
		} else if (B.equals(name)) {
			result[2] = 1;
		} else if (C_AGAIN.equals(name)) {
			result[3] = 0.95f;
			result[4] = (float) Math.sqrt(1 - 0.95 * 0.95);
		} else {
			result[3] = 1;
		}
		return result;
	}
}
