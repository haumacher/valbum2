/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.TestImageServletPut.FakeResponse;
import de.haumacher.imageServer.faces.FaceDetection;
import de.haumacher.imageServer.faces.FaceStore;
import de.haumacher.imageServer.shared.model.Person;
import java.io.File;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.util.Collections;
import java.util.List;

/**
 * The face store of issue #341 behind the servlet: a name given with <code>?action=tag-faces</code>
 * is felt in another album, a merge of persons is felt everywhere, and the photographs it finds are
 * the rows of the search, whose album paths are spelled as the store's.
 *
 * <p>
 * Driven with the synthetic faces of {@link TestFacePrototypes}: one face per photograph, whose
 * numbers depend on the portrait alone.
 * </p>
 */
@SuppressWarnings("javadoc")
public class TestFaceStoreServlet extends FacesTestCase {

	private static final String NESTED = "2024/Sub Album";

	private static final int DIMENSIONS = 128;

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

	public void testANameIsFeltInAnotherAlbumAndFoundByTheSearch() throws Exception {
		createSpace(A_ONE, B);
		File nested = addAlbum(NESTED, A_TWO);
		index();
		FaceStore store = _servlet.faces().recognition().faceStore();
		store.settle();
		assertEquals(List.of(), store.matched(List.of("anybody")));

		Person anna = created("Anna");
		tag(ALBUM, assignment(A_ONE, 0, anna.getId(), "CONFIRMED"));
		store.settle();
		assertEquals("Recognised in the other album, right behind the request.",
			List.of(new FaceStore.Photograph(NESTED, A_TWO)), store.matched(List.of(anna.getId())));

		_servlet.searchIndex().treeChanged(nested);
		long id = photoId(NESTED, A_TWO);
		assertTrue("The search knows the photograph.", id > 0);
		long[] ids = store.matchedPhotoIds(List.of(anna.getId()));
		assertEquals(1, ids.length);
		assertEquals(id, ids[0]);

		// Bob named on B, merged into Anna: the match is the survivor's.
		Person bob = created("Bob");
		tag(ALBUM, assignment(B, 0, bob.getId(), "CONFIRMED"));
		FakeResponse merged = post("/", "merge-persons",
			"{\"into\":\"" + bob.getId() + "\",\"from\":\"" + anna.getId() + "\"}", _adminToken);
		assertEquals(merged.body(), 200, merged.status());
		store.settle();
		assertEquals(List.of(new FaceStore.Photograph(NESTED, A_TWO)), store.matched(List.of(bob.getId())));
		assertEquals(List.of(), store.matched(List.of(anna.getId())));
	}

	private long photoId(String album, String name) {
		return _servlet.spaceIndex().read(connection -> {
			try (PreparedStatement select = connection.prepareStatement(
				"SELECT p.id FROM photos p JOIN albums a ON a.id = p.album WHERE a.path = ? AND p.name = ?")) {
				select.setString(1, album);
				select.setString(2, name);
				try (ResultSet rows = select.executeQuery()) {
					return Long.valueOf(rows.next() ? rows.getLong(1) : -1);
				}
			}
		}, Long.valueOf(-1)).longValue();
	}

	private Person created(String name) throws Exception {
		FakeResponse response = post("/", "create-person", "{\"name\":\"" + name + "\"}", _adminToken);
		assertEquals(response.body(), 200, response.status());
		return Person.readPerson(reader(response.body()));
	}

	private void tag(String folder, String... assignments) throws Exception {
		FakeResponse response = post("/" + folder + "/", "tag-faces",
			"{\"faces\":[" + String.join(",", assignments) + "]}", _adminToken);
		assertEquals(response.body(), 200, response.status());
	}

	private static String assignment(String image, int face, String person, String state) {
		return "{\"image\":\"" + image + "\",\"face\":" + face + ",\"person\":\"" + person
			+ "\",\"state\":\"" + state + "\"}";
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
