/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import static de.haumacher.imageServer.TestSavedSearch.and;
import static de.haumacher.imageServer.TestSavedSearch.person;
import static de.haumacher.imageServer.TestSavedSearch.write;

import de.haumacher.imageServer.TestImageServletPut.FakeResponse;
import de.haumacher.imageServer.faces.FaceDetection;
import de.haumacher.imageServer.shared.model.AlbumInfo;
import de.haumacher.imageServer.shared.model.AlbumPart;
import de.haumacher.imageServer.shared.model.FaceInfo;
import de.haumacher.imageServer.shared.model.FaceState;
import de.haumacher.imageServer.shared.model.ImagePart;
import de.haumacher.imageServer.shared.model.Person;
import de.haumacher.imageServer.shared.model.Resource;
import de.haumacher.imageServer.shared.model.SearchQuery;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;

/**
 * Probe of the person search of issue #341 composed with what moves photographs and people: a
 * recognised photograph moved to another album, persons merged, a restart, the confirmed photograph
 * thrown away &mdash; the search for a person finds exactly the photographs in which the album
 * answer says "confirmed" or suggests them, with no background step called in between.
 */
@SuppressWarnings("javadoc")
public class TestSearchRecognisedProbe extends FacesTestCase {

	private static final String SECOND = "2024-06-01 Second";

	private static final String THIRD = "2024-07-01 Third";

	@Override
	protected void setUp() throws Exception {
		super.setUp();
		FaceDetection.setDetector(preview -> {
			String name = preview.getName();
			if (name.startsWith(PreviewCache.PREVIEW_PREFIX)) {
				name = name.substring(PreviewCache.PREVIEW_PREFIX.length());
			}
			return new FaceDetection.Result(800, 600,
				List.of(new FaceDetection.Detected(300, 200, 200, 200, 0.99, embeddingOf(name))));
		});
	}

	public void testTheSearchFollowsMovesMergesARestartAndTheTrash() throws Exception {
		createSpace(A_ONE, B);
		addAlbum(SECOND, A_TWO, C);
		index();
		Person anna = created("Anna");
		Person bob = created("Bob");

		tag(ALBUM, A_ONE, anna.getId(), "CONFIRMED");
		assertFound("Confirmed and recognised.", anna, ALBUM + "/" + A_ONE, SECOND + "/" + A_TWO);

		// The recognised photograph moves on.
		Path third = _base.resolve(THIRD);
		Files.createDirectories(third);
		Files.write(third.resolve("index.json"),
			"[\"AlbumInfo\",{\"title\":\"Third\",\"parts\":[]}]".getBytes(StandardCharsets.UTF_8));
		FakeResponse moved = post("/" + SECOND + "/", "move",
			"{\"target\":\"" + THIRD + "\",\"names\":[{\"name\":\"" + A_TWO + "\"}]}", _adminToken);
		assertEquals(moved.body(), 200, moved.status());
		if (album("/" + THIRD + "/", _adminToken).isFacesPending()) {
			index();
		}
		assertFound("Found where the photograph is now, and no longer where it was.", anna, ALBUM + "/" + A_ONE,
			THIRD + "/" + A_TWO);

		// Anna turns out to be Bob.
		FakeResponse merged = post("/", "merge-persons",
			"{\"into\":\"" + bob.getId() + "\",\"from\":\"" + anna.getId() + "\"}", _adminToken);
		assertEquals(merged.body(), 200, merged.status());
		assertFound("The survivor has the confirmed and the recognised photograph.", bob, ALBUM + "/" + A_ONE,
			THIRD + "/" + A_TWO);

		restart();
		assertFound("After a restart.", bob, ALBUM + "/" + A_ONE, THIRD + "/" + A_TWO);

		// The only confirmed photograph goes into the trash.
		FakeResponse deleted = post("/" + ALBUM + "/", "delete",
			"{\"target\":\"\",\"names\":[{\"name\":\"" + A_ONE + "\"}]}", _adminToken);
		assertEquals(deleted.body(), 200, deleted.status());
		assertFound("Nobody vouches for Bob any more.", bob);
	}

	/** The search finds exactly the given photographs, and the album answers say the same about each. */
	private void assertFound(String message, Person person, String... expected) throws Exception {
		List<String> found = search(and(person(person.getId())));
		assertEquals(message, List.of(expected), found);
		for (String album : new String[] { ALBUM, SECOND, THIRD }) {
			if (!_base.resolve(album).toFile().isDirectory()) {
				continue;
			}
			for (ImagePart image : images(album("/" + album + "/", _adminToken))) {
				boolean theirs = false;
				for (FaceInfo face : image.getFaces()) {
					boolean named = face.getState() == FaceState.CONFIRMED || face.getState() == FaceState.UNDECIDED;
					theirs |= named && person.getId().equals(face.getPerson());
				}
				assertEquals(message + " The album answer of '" + album + "/" + image.getName() + "'.", theirs,
					found.contains(album + "/" + image.getName()));
			}
		}
	}

	private List<String> search(SearchQuery query) throws Exception {
		FakeResponse response = post("/", ImageServlet.SEARCH_ACTION, write(query), _adminToken);
		assertEquals(response.body(), 200, response.status());
		List<String> result = new ArrayList<>();
		for (AlbumPart part : ((AlbumInfo) Resource.readResource(reader(response.body()))).getParts()) {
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
