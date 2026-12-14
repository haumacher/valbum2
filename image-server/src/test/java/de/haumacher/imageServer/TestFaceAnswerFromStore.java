/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.TestImageServletPut.FakeResponse;
import de.haumacher.imageServer.faces.FaceDetection;
import de.haumacher.imageServer.shared.model.FaceInfo;
import de.haumacher.imageServer.shared.model.FaceState;
import de.haumacher.imageServer.shared.model.ImagePart;
import de.haumacher.imageServer.shared.model.Person;
import de.haumacher.imageServer.shared.model.Resource;
import de.haumacher.imageServer.shared.model.ShareLinkCreated;
import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.sql.Statement;
import java.util.Arrays;
import java.util.List;

/**
 * The album answer from the face store, see issue #341 (slice 3): the faces, their numbers, their
 * decisions, suggestions and candidates exactly as an answer judged from the album's caches, and no
 * read of the face cache where the store holds the album current.
 *
 * <p>
 * Driven with the synthetic faces of {@link TestFacePrototypes}, and <code>duo.jpg</code>, an "A" and
 * a "B" side by side.
 * </p>
 */
@SuppressWarnings("javadoc")
public class TestFaceAnswerFromStore extends FacesTestCase {

	private static final String SECOND = "2024-06-01 Second";

	private static final String DUO = "duo.jpg";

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

	/**
	 * Every kind of face and decision: the answer from the store is the answer judged from the caches,
	 * field by field, and it reads no face cache.
	 */
	public void testTheAnswerFromTheStoreIsTheAnswerJudgedAsBefore() throws Exception {
		createSpace(A_ONE, A_TWO, B, C);
		addPhotograph(ALBUM, DUO, B);
		addAlbum(SECOND, A_TWO);
		index();
		Person anna = created("Anna");
		Person ben = created("Ben");
		tag(ALBUM, A_ONE, 0, anna.getId(), "CONFIRMED");
		tag(ALBUM, B, 0, ben.getId(), "CONFIRMED");
		tag(ALBUM, C, 0, anna.getId(), "REJECTED");
		// The first face of the duo is no face: the second keeps its number.
		tag(ALBUM, DUO, 0, "", "NOT_A_FACE");

		String judged = listing(ALBUM);
		int reads = _servlet.faces().cacheReads();
		String stored = listing(ALBUM);
		assertEquals("No face cache read for an album the store holds current.", reads,
			_servlet.faces().cacheReads());
		assertEquals("The same answer, field by field.", judged, stored);

		// After a restart too: nothing of it is kept in memory. (Its check of the rule done first:
		// while every match may be judged again, an album is judged itself.)
		restart();
		_servlet.faces().recognition().faceStore().settle();
		reads = _servlet.faces().cacheReads();
		assertEquals(judged, listing(ALBUM));
		assertEquals("No face cache read after a restart.", reads, _servlet.faces().cacheReads());

		ImagePart two = image(album("/" + ALBUM + "/", _adminToken), A_TWO);
		assertEquals("Recognised.", anna.getId(), two.getFaces().get(0).getPerson());
		assertFalse(two.getFaces().get(0).isConfirmed());
		assertTrue("No guesses unless asked for.", two.getFaces().get(0).getCandidates().isEmpty());

		// Asked for the guesses: from the store, judged per answer, as the answer judged before.
		reads = _servlet.faces().cacheReads();
		String asked = listing(ALBUM, true);
		assertEquals(reads, _servlet.faces().cacheReads());
		ImagePart guessed = image((de.haumacher.imageServer.shared.model.AlbumInfo) Resource.readResource(reader(asked)),
			A_TWO);
		assertEquals(anna.getId(), guessed.getFaces().get(0).getCandidates().get(0).getPerson());
		assertEquals("The guesses as judged before, byte for byte.", judgedFresh(ALBUM, true), asked);
		_servlet.faces().recognition().faceStore().settle();
		listing(ALBUM);
		ImagePart duo = image(album("/" + ALBUM + "/", _adminToken), DUO);
		assertEquals(1, duo.getFaces().size());
		assertEquals("The hidden face keeps its number.", 1, duo.getFaces().get(0).getIndex());
		assertEquals("Ben is confirmed on the other photograph.", ben.getId(), duo.getFaces().get(0).getPerson());
		ImagePart c = image(album("/" + ALBUM + "/", _adminToken), C);
		assertEquals(FaceState.REJECTED, c.getFaces().get(0).getState());

		// A naming in another album: the next listing of this one answers it, from the store.
		tag(SECOND, A_TWO, 0, ben.getId(), "CONFIRMED");
		reads = _servlet.faces().cacheReads();
		String after = listing(ALBUM);
		assertEquals(reads, _servlet.faces().cacheReads());
		_servlet.faces().recognition().faceStore().settle();
		assertEquals("Judged as before, after the naming.", judgedFresh(ALBUM, false), after);
	}

	/**
	 * An album the store has not read (an index without its faces) is answered by judging its caches,
	 * with every suggestion, and the next listing comes from the store.
	 */
	public void testAnAlbumTheStoreHasNotReadIsJudgedAsBefore() throws Exception {
		createSpace(A_ONE, A_TWO);
		index();
		Person anna = created("Anna");
		tag(ALBUM, A_ONE, 0, anna.getId(), "CONFIRMED");
		String before = listing(ALBUM);
		assertTrue(_servlet.spaceIndex().write(connection -> {
			try (Statement statement = connection.createStatement()) {
				statement.executeUpdate("DELETE FROM faces");
				statement.executeUpdate("UPDATE face_albums SET faces = NULL");
			}
		}));
		restart();
		_servlet.faces().recognition().faceStore().settle();
		int reads = _servlet.faces().cacheReads();
		assertEquals("Not one suggestion fewer.", before, listing(ALBUM));
		assertEquals("Judged from the caches.", reads + 1, _servlet.faces().cacheReads());
		assertEquals(before, listing(ALBUM));
		assertEquals("And the next from the store.", reads + 1, _servlet.faces().cacheReads());
	}

	/** The viewer's own description of a photograph carries its faces, for a member alone. */
	public void testThePhotographAloneCarriesItsSuggestion() throws Exception {
		createSpace(A_ONE, A_TWO);
		index();
		Person anna = created("Anna");
		tag(ALBUM, A_ONE, 0, anna.getId(), "CONFIRMED");

		ImagePart alone = photo(A_TWO, _adminToken, true);
		assertTrue("No guesses unless asked for.", photo(A_TWO, _adminToken, false).getFaces().get(0).getCandidates()
			.isEmpty());
		assertEquals(1, alone.getFaces().size());
		FaceInfo face = alone.getFaces().get(0);
		assertEquals("The suggestion.", anna.getId(), face.getPerson());
		assertFalse(face.isConfirmed());
		assertEquals(anna.getId(), face.getCandidates().get(0).getPerson());
		assertEquals("The same face as the album answers.",
			image(album("/" + ALBUM + "/", _adminToken), A_TWO).getFaces().get(0).getX(), face.getX());

		FakeResponse shared = post("/" + ALBUM + "/", "share", "{\"label\":\"Look\",\"expires\":\"\",\"maxPrivacy\":0,"
			+ "\"minRating\":0,\"rights\":[{\"name\":\"view\"}]}", _adminToken);
		assertEquals(shared.body(), 200, shared.status());
		String link = ShareLinkCreated.readShareLinkCreated(reader(shared.body())).getToken();
		assertTrue("A link visitor sees no face.", photoOfLink(A_TWO, link).getFaces().isEmpty());
		assertTrue("Nor a tag.", photoOfLink(A_ONE, link).getTags().isEmpty());
	}

	// --- Helpers. ---

	private String listing(String album) throws Exception {
		return listing(album, false);
	}

	private String listing(String album, boolean candidates) throws Exception {
		FakeResponse response = candidates ? get("/" + album + "/", "json", _adminToken, TestFaceCandidates.ASKED)
			: get("/" + album + "/", "json", _adminToken);
		assertEquals(response.body(), 200, response.status());
		return response.body();
	}

	/**
	 * The listing of the given album judged from its caches, as before the store: the store forgets
	 * every album's faces first.
	 */
	private String judgedFresh(String album, boolean candidates) throws Exception {
		assertTrue(_servlet.spaceIndex().write(connection -> {
			try (Statement statement = connection.createStatement()) {
				statement.executeUpdate("UPDATE face_albums SET faces = NULL");
			}
		}));
		restart();
		int reads = _servlet.faces().cacheReads();
		String result = listing(album, candidates);
		assertEquals("Judged from the caches.", reads + 1, _servlet.faces().cacheReads());
		return result;
	}

	private ImagePart photo(String name, String token, boolean candidates) throws Exception {
		FakeResponse response = candidates ? get("/" + ALBUM + "/" + name, "json", token, TestFaceCandidates.ASKED)
			: get("/" + ALBUM + "/" + name, "json", token);
		assertEquals(response.body(), 200, response.status());
		return (ImagePart) Resource.readResource(reader(response.body()));
	}

	/** The photograph as a link visitor is answered it, asking for the guesses as well. */
	private ImagePart photoOfLink(String name, String link) throws Exception {
		FakeResponse response = get("/" + name, "json", link, TestFaceCandidates.ASKED);
		assertEquals(response.body(), 200, response.status());
		return (ImagePart) Resource.readResource(reader(response.body()));
	}

	/** Copies the given portrait under another name, with other contents, so that it is a photograph of its own. */
	private void addPhotograph(String album, String name, String portrait) throws Exception {
		Path folder = _base.resolve(album);
		Files.createDirectories(folder);
		byte[] bytes = Files.readAllBytes(new File(PORTRAITS, portrait).toPath());
		byte[] other = Arrays.copyOf(bytes, bytes.length + name.length());
		System.arraycopy(name.getBytes(StandardCharsets.UTF_8), 0, other, bytes.length, name.length());
		Files.write(folder.resolve(name), other);
	}

	private Person created(String name) throws Exception {
		FakeResponse response = post("/", "create-person", "{\"name\":\"" + name + "\"}", _adminToken);
		assertEquals(response.body(), 200, response.status());
		return Person.readPerson(reader(response.body()));
	}

	private void tag(String folder, String image, int face, String person, String state) throws Exception {
		FakeResponse response = post("/" + folder + "/", "tag-faces", "{\"faces\":[{\"image\":\"" + image
			+ "\",\"face\":" + face + ",\"person\":\"" + person + "\",\"state\":\"" + state + "\"}]}", _adminToken);
		assertEquals(response.body(), 200, response.status());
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
		} else {
			result[3] = 1;
		}
		return result;
	}
}
