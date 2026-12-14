/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.TestImageServletPut.FakeResponse;
import de.haumacher.imageServer.faces.FaceDetection;
import de.haumacher.imageServer.faces.FaceStore;
import de.haumacher.imageServer.shared.model.FaceInfo;
import de.haumacher.imageServer.shared.model.FaceState;
import de.haumacher.imageServer.shared.model.ImagePart;
import de.haumacher.imageServer.shared.model.Person;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Collections;
import java.util.List;

/**
 * Probe of the face store of issue #341: through a life of ordinary requests &mdash; a name given, a
 * photograph moved to another album, a restart, a rejection and its withdrawal, the confirmed
 * photograph thrown away &mdash; the match the store keeps for a photograph is always the suggestion
 * the album answers for it.
 */
@SuppressWarnings("javadoc")
public class TestFaceStoreProbe extends FacesTestCase {

	private static final String ELSEWHERE = "2024-06-01 Elsewhere";

	private static final String AGAIN = "2024-07-01 Again";

	@Override
	protected void setUp() throws Exception {
		super.setUp();
		FaceDetection.setDetector(preview -> {
			String name = preview.getName();
			if (name.startsWith(PreviewCache.PREVIEW_PREFIX)) {
				name = name.substring(PreviewCache.PREVIEW_PREFIX.length());
			}
			return new FaceDetection.Result(800, 600, Collections.singletonList(
				new FaceDetection.Detected(300, 200, 200, 200, 0.99, embeddingOf(name))));
		});
	}

	public void testTheStoredMatchIsTheAnsweredSuggestionThroughALifeOfRequests() throws Exception {
		createSpace(A_ONE, B);
		addAlbum(ELSEWHERE, A_TWO, C);
		index();
		Person anna = created("Anna");
		assertMatched("Nobody named yet.", anna);

		tag(ALBUM, A_ONE, anna.getId(), "CONFIRMED");
		assertMatched("Named in one album, recognised in the other.", anna, ELSEWHERE, A_TWO);
		assertEquals(anna.getId(), suggestion(ELSEWHERE, A_TWO));

		// The recognised photograph moves to a third album.
		Path again = _base.resolve(AGAIN);
		Files.createDirectories(again);
		Files.write(again.resolve("index.json"),
			"[\"AlbumInfo\",{\"title\":\"Again\",\"parts\":[]}]".getBytes(StandardCharsets.UTF_8));
		FakeResponse moved = post("/" + ELSEWHERE + "/", "move",
			"{\"target\":\"" + AGAIN + "\",\"names\":[{\"name\":\"" + A_TWO + "\"}]}", _adminToken);
		assertEquals(moved.body(), 200, moved.status());
		if (album("/" + AGAIN + "/", _adminToken).isFacesPending()) {
			index();
		}
		assertEquals(anna.getId(), suggestion(AGAIN, A_TWO));
		assertMatched("Recognised where the photograph is now, and nowhere else.", anna, AGAIN, A_TWO);

		// A restart reads what was kept.
		restart();
		assertMatched("Kept across a restart.", anna, AGAIN, A_TWO);
		assertEquals(anna.getId(), suggestion(AGAIN, A_TWO));

		// "Not Anna" on the recognised face, and taken back.
		tag(AGAIN, A_TWO, anna.getId(), "REJECTED");
		assertMatched("A rejected face is recognised as nobody.", anna);
		tag(AGAIN, A_TWO, "", "UNDECIDED");
		assertEquals(anna.getId(), suggestion(AGAIN, A_TWO));
		assertMatched("The rejection taken back, recognised again.", anna, AGAIN, A_TWO);

		// The only confirmed photograph of Anna goes into the trash.
		FakeResponse deleted = post("/" + ALBUM + "/", "delete",
			"{\"target\":\"\",\"names\":[{\"name\":\"" + A_ONE + "\"}]}", _adminToken);
		assertEquals(deleted.body(), 200, deleted.status());
		assertMatched("Nobody vouches for Anna any more, with no album listed in between.", anna);
		assertEquals("", suggestion(AGAIN, A_TWO));
	}

	private void assertMatched(String message, Person person, String... albumAndName) throws Exception {
		FaceStore store = _servlet.faces().recognition().faceStore();
		store.settle();
		List<FaceStore.Photograph> expected = albumAndName.length == 0 ? List.of()
			: List.of(new FaceStore.Photograph(albumAndName[0], albumAndName[1]));
		assertEquals(message, expected, store.matched(List.of(person.getId())));
	}

	private String suggestion(String folder, String name) throws Exception {
		ImagePart image = image(album("/" + folder + "/", _adminToken), name);
		assertFalse("No face in '" + folder + "/" + name + "'.", image.getFaces().isEmpty());
		FaceInfo face = image.getFaces().get(0);
		return face.getState() != FaceState.UNDECIDED || face.isConfirmed() ? "" : face.getPerson();
	}

	private Person created(String name) throws Exception {
		FakeResponse response = post("/", "create-person", "{\"name\":\"" + name + "\"}", _adminToken);
		assertEquals(response.body(), 200, response.status());
		return Person.readPerson(reader(response.body()));
	}

	private void tag(String folder, String image, String person, String state) throws Exception {
		FakeResponse response = post("/" + folder + "/", "tag-faces", "{\"faces\":[{\"image\":\"" + image
			+ "\",\"face\":0,\"person\":\"" + person + "\",\"state\":\"" + state + "\"}]}", _adminToken);
		assertEquals(response.body(), 200, response.status());
	}

	private static float[] embeddingOf(String name) {
		float[] result = new float[128];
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
