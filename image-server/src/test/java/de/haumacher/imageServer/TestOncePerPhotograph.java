/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import static de.haumacher.imageServer.TestFaceCandidates.assignment;
import static de.haumacher.imageServer.TestFaceCandidates.candidates;
import static de.haumacher.imageServer.TestFaceCandidates.mix;
import static de.haumacher.imageServer.TestFaceCandidates.suggestion;

import de.haumacher.imageServer.TestImageServletPut.FakeResponse;
import de.haumacher.imageServer.faces.FaceDetection;
import de.haumacher.imageServer.shared.model.FaceInfo;
import de.haumacher.imageServer.shared.model.FaceState;
import de.haumacher.imageServer.shared.model.ImagePart;
import de.haumacher.imageServer.shared.model.Person;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * The faces of one photograph judged together in an album answer, see issue #342: in one
 * photograph every person is at most once.
 *
 * <p>
 * Driven with a detector of its own, as {@link TestFaceCandidates} is, which finds two faces in
 * {@link #C}: the similarity of each to Anna (the first axis) and to Bob (the third) is set by
 * hand.
 * </p>
 */
@SuppressWarnings("javadoc")
public class TestOncePerPhotograph extends FacesTestCase {

	private static final String ELSEWHERE = TestFaceCandidates.ELSEWHERE;

	private static final int DIMENSIONS = 128;

	/** The faces each portrait is described by, left to right. */
	private final Map<String, List<float[]>> _faces = new HashMap<>();

	@Override
	protected void setUp() throws Exception {
		super.setUp();
		_faces.put(A_ONE, List.of(axis(0)));
		_faces.put(B, List.of(axis(2)));
		FaceDetection.setDetector(preview -> {
			String name = preview.getName();
			if (name.startsWith(PreviewCache.PREVIEW_PREFIX)) {
				name = name.substring(PreviewCache.PREVIEW_PREFIX.length());
			}
			List<float[]> embeddings = _faces.getOrDefault(name, List.of(axis(5)));
			List<FaceDetection.Detected> found = new ArrayList<>();
			for (int n = 0; n < embeddings.size(); n++) {
				// One face in the middle, as TestFaceCandidates has it; two side by side.
				int x = embeddings.size() == 1 ? 300 : 50 + 400 * n;
				found.add(new FaceDetection.Detected(x, 200, 200, 200, 0.99, embeddings.get(n)));
			}
			return new FaceDetection.Result(800, 600, found);
		});
	}

	/** Two faces both like Anna: the more similar one is suggested Anna, the other is not. */
	public void testTheMoreSimilarFaceOfTheTwoIsSuggested() throws Exception {
		_faces.put(C, List.of(mix(0.70, 0.20), mix(0.90, 0.10)));
		Person[] named = annaAndBob();

		List<FaceInfo> faces = faces(ELSEWHERE, C);
		assertEquals("", suggestion(faces.get(0)));
		assertEquals(named[0].getId(), suggestion(faces.get(1)));
		assertEquals("Anna is a guess of the nearer face only.", List.of(named[1].getId()), candidates(faces.get(0)));
		assertEquals(List.of(named[0].getId()), candidates(faces.get(1)));
	}

	/**
	 * Anna confirmed on one face: no other face of the photograph is suggested her or guessed her;
	 * the same face in another photograph still is.
	 */
	public void testAConfirmedPersonBlocksTheOtherFaces() throws Exception {
		_faces.put(C, List.of(mix(0.90, 0.10), mix(0.80, 0.10)));
		_faces.put(A_TWO, List.of(mix(0.80, 0.10)));
		Person[] named = annaAndBob(A_TWO);
		tag(ELSEWHERE, assignment(C, 1, named[0].getId(), "CONFIRMED"));

		List<FaceInfo> faces = faces(ELSEWHERE, C);
		assertEquals(FaceState.CONFIRMED, faces.get(1).getState());
		assertEquals("Anna is the other face.", "", suggestion(faces.get(0)));
		assertEquals("And no guess of it.", List.of(named[1].getId()), candidates(faces.get(0)));

		FaceInfo alone = faces(ELSEWHERE, A_TWO).get(0);
		assertEquals("Alone in its photograph the face is Anna.", named[0].getId(), suggestion(alone));
	}

	/** A face called no face is not answered and takes nobody from the others. */
	public void testAnIgnoredFaceBlocksNobody() throws Exception {
		_faces.put(C, List.of(mix(0.90, 0.10), mix(0.70, 0.20)));
		Person[] named = annaAndBob();
		assertEquals("", suggestion(faces(ELSEWHERE, C).get(1)));

		tag(ELSEWHERE, assignment(C, 0, "", "NOT_A_FACE"));

		List<FaceInfo> faces = faces(ELSEWHERE, C);
		assertEquals("The ignored face is not answered.", 1, faces.size());
		assertEquals(1, faces.get(0).getIndex());
		assertEquals("Anna is free for the other face.", named[0].getId(), suggestion(faces.get(0)));
	}

	/**
	 * A rejected face is untouched: it keeps its rejection, is guessed without the rejected person,
	 * and takes nobody from an undecided face.
	 */
	public void testARejectedFaceBlocksNobody() throws Exception {
		_faces.put(C, List.of(mix(0.90, 0.10), mix(0.70, 0.20)));
		Person[] named = annaAndBob();
		tag(ELSEWHERE, assignment(C, 0, named[0].getId(), "REJECTED"));

		List<FaceInfo> faces = faces(ELSEWHERE, C);
		assertEquals(FaceState.REJECTED, faces.get(0).getState());
		assertEquals(named[0].getId(), faces.get(0).getPerson());
		assertEquals(List.of(named[1].getId()), candidates(faces.get(0)));
		assertEquals("The rejection takes Anna from nobody.", named[0].getId(), suggestion(faces.get(1)));
		assertEquals(List.of(named[0].getId(), named[1].getId()), candidates(faces.get(1)));

		// A person confirmed in the photograph is no guess of the rejected face either.
		tag(ELSEWHERE, assignment(C, 1, named[1].getId(), "CONFIRMED"));
		assertEquals("Not Anna, and Bob is the other face.", List.of(), candidates(faces(ELSEWHERE, C).get(0)));
	}

	/** Two very similar faces of one photograph are two groups of the persons editor. */
	public void testTwoFacesOfOnePhotographAreTwoGroups() throws Exception {
		_faces.put(C, List.of(mix(0.90, 0.10), mix(0.89, 0.12)));
		_faces.put(A_TWO, List.of(mix(0.90, 0.11)));
		annaAndBob(A_TWO);

		List<FaceInfo> faces = faces(ELSEWHERE, C);
		assertFalse(faces.get(0).getCluster().isEmpty());
		assertFalse("One photograph, two persons.", faces.get(0).getCluster().equals(faces.get(1).getCluster()));
		String other = faces(ELSEWHERE, A_TWO).get(0).getCluster();
		assertTrue("The face of the other photograph joins one of them.",
			other.equals(faces.get(0).getCluster()) || other.equals(faces.get(1).getCluster()));
	}

	// --- Helpers. ---

	/** Anna and Bob, each confirmed on their own portrait, and {@link #C} (and more) in another album. */
	private Person[] annaAndBob(String... more) throws Exception {
		createSpace(A_ONE, B);
		String[] others = new String[more.length + 1];
		others[0] = C;
		System.arraycopy(more, 0, others, 1, more.length);
		addAlbum(ELSEWHERE, others);
		index();
		Person anna = created("Anna");
		Person bob = created("Bob");
		tag(ALBUM, assignment(A_ONE, 0, anna.getId(), "CONFIRMED"));
		tag(ALBUM, assignment(B, 0, bob.getId(), "CONFIRMED"));
		return new Person[] { anna, bob };
	}

	private List<FaceInfo> faces(String folder, String name) throws Exception {
		// With the guesses, which an answer carries where they are asked for (issue #341).
		FakeResponse response = get("/" + folder + "/", "json", _adminToken, TestFaceCandidates.ASKED);
		assertEquals(response.body(), 200, response.status());
		ImagePart image = image((de.haumacher.imageServer.shared.model.AlbumInfo) de.haumacher.imageServer.shared.model.Resource
			.readResource(reader(response.body())), name);
		assertFalse("No face in '" + folder + "/" + name + "'.", image.getFaces().isEmpty());
		return image.getFaces();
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

	private static float[] axis(int dimension) {
		float[] result = new float[DIMENSIONS];
		result[dimension] = 1;
		return result;
	}
}
