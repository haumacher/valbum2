/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.TestImageServletPut.FakeResponse;
import de.haumacher.imageServer.faces.FaceDetection;
import de.haumacher.imageServer.shared.model.FaceCandidate;
import de.haumacher.imageServer.shared.model.FaceInfo;
import de.haumacher.imageServer.shared.model.FaceState;
import de.haumacher.imageServer.shared.model.ImagePart;
import de.haumacher.imageServer.shared.model.Person;
import de.haumacher.imageServer.shared.model.ShareLinkCreated;
import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * The two persons a face looks most like, answered with every face nobody has said who it is
 * (issue #340).
 *
 * <p>
 * Driven with a detector of its own, as {@link TestFaceRecognition} is: every portrait is described
 * by a vector the test chooses, so the similarity of a face to Anna (the first axis) and to Bob (the
 * third) is set by hand.
 * </p>
 *
 * @author <a href="mailto:haui@haumacher.de">Bernhard Haumacher</a>
 */
@SuppressWarnings("javadoc")
public class TestFaceCandidates extends FacesTestCase {

	/** The album the guesses are asked in. */
	static final String ELSEWHERE = "2024-06-01 Elsewhere";

	private static final int DIMENSIONS = 128;

	/** Anna's confirmed face is the first axis. */
	private static final int ANNA = 0;

	/** Bob's confirmed face is the third axis. */
	private static final int BOB = 2;

	/** The vector each portrait is described by, see {@link #setUp()}. */
	final Map<String, float[]> _embeddings = new HashMap<>();

	@Override
	protected void setUp() throws Exception {
		super.setUp();
		_embeddings.put(A_ONE, axis(ANNA));
		_embeddings.put(B, axis(BOB));
		FaceDetection.setDetector(preview -> {
			String name = preview.getName();
			if (name.startsWith(PreviewCache.PREVIEW_PREFIX)) {
				name = name.substring(PreviewCache.PREVIEW_PREFIX.length());
			}
			float[] embedding = _embeddings.get(name);
			return new FaceDetection.Result(800, 600, Collections.singletonList(
				new FaceDetection.Detected(300, 200, 200, 200, 0.99, embedding == null ? axis(5) : embedding)));
		});
	}

	/** Below the threshold for both: no suggestion, and still both, the more similar first. */
	public void testBelowTheThresholdTwoCandidatesAndNoSuggestion() throws Exception {
		_embeddings.put(C, mix(0.20, 0.30));
		Person[] named = annaAndBob(C);

		FaceInfo face = face(ELSEWHERE, C);
		assertEquals("Nobody is suggested.", "", suggestion(face));
		assertEquals(List.of(named[1].getId(), named[0].getId()), candidates(face));
	}

	/** Inside the margin of two people: no suggestion, both candidates. */
	public void testInsideTheMarginBothAndNoSuggestion() throws Exception {
		_embeddings.put(C, mix(0.70, 0.68));
		Person[] named = annaAndBob(C);

		FaceInfo face = face(ELSEWHERE, C);
		assertEquals("A coin is no suggestion.", "", suggestion(face));
		assertEquals(List.of(named[0].getId(), named[1].getId()), candidates(face));
	}

	/** A suggested face has the suggested person first. */
	public void testTheSuggestionIsTheFirstCandidate() throws Exception {
		_embeddings.put(C, mix(0.30, 0.90));
		Person[] named = annaAndBob(C);

		FaceInfo face = face(ELSEWHERE, C);
		assertEquals(named[1].getId(), suggestion(face));
		assertEquals(List.of(named[1].getId(), named[0].getId()), candidates(face));
	}

	/** A person a face was rejected for is never a candidate of it. */
	public void testARejectedPersonIsNoCandidate() throws Exception {
		_embeddings.put(C, mix(0.90, 0.30));
		Person[] named = annaAndBob(C);
		tag(ELSEWHERE, assignment(C, 0, named[0].getId(), "REJECTED"));

		FaceInfo face = face(ELSEWHERE, C);
		assertEquals(FaceState.REJECTED, face.getState());
		assertEquals("Bob alone is left.", List.of(named[1].getId()), candidates(face));
	}

	/** One named person is one candidate; nobody named is none. */
	public void testOneNamedPersonIsOneCandidateAndNoneIsNone() throws Exception {
		_embeddings.put(C, mix(0.10, 0.10));
		createSpace(A_ONE, B);
		addAlbum(ELSEWHERE, C);
		index();
		assertEquals("Nobody named, nobody guessed.", List.of(), candidates(face(ELSEWHERE, C)));

		Person anna = created("Anna");
		confirm(ALBUM, A_ONE, anna);
		assertEquals(List.of(anna.getId()), candidates(face(ELSEWHERE, C)));
		assertEquals("Not similar enough to be suggested.", "", suggestion(face(ELSEWHERE, C)));
	}

	/** A confirmed face is that person, and has no candidates. */
	public void testAConfirmedFaceHasNoCandidates() throws Exception {
		_embeddings.put(C, mix(0.50, 0.40));
		Person[] named = annaAndBob(C);
		confirm(ELSEWHERE, C, named[1]);

		FaceInfo face = face(ELSEWHERE, C);
		assertEquals(FaceState.CONFIRMED, face.getState());
		assertEquals(List.of(), candidates(face));
		assertEquals("Anna's and Bob's own faces neither.", List.of(), candidates(face(ALBUM, A_ONE)));
	}

	/** Merged persons are answered as the survivor, and only once. */
	public void testAMergedPersonIsTheSurvivorAndNotTwice() throws Exception {
		float[] likeBob = axis(4);
		likeBob[BOB] = 0.95f;
		likeBob[4] = (float) Math.sqrt(1 - 0.95 * 0.95);
		_embeddings.put(A_TWO, likeBob);
		_embeddings.put(C, mix(0.60, 0.50));
		createSpace(A_ONE, A_TWO, B);
		addAlbum(ELSEWHERE, C);
		index();
		Person anna = created("Anna");
		Person annie = created("Annie");
		Person bob = created("Bob");
		confirm(ALBUM, A_ONE, anna);
		// Annie looks nearly like Bob, and a little less like this face than he does.
		confirm(ALBUM, A_TWO, annie);
		confirm(ALBUM, B, bob);
		assertEquals(List.of(anna.getId(), bob.getId()), candidates(face(ELSEWHERE, C)));

		assertEquals(200, post("/", "merge-persons",
			"{\"into\":\"" + anna.getId() + "\",\"from\":\"" + bob.getId() + "\"}", _adminToken).status());
		assertEquals("Bob's face counts for Anna now, and she stands once.",
			List.of(anna.getId(), annie.getId()), candidates(face(ELSEWHERE, C)));
	}

	/** A share link and an anonymous visitor are answered no face and so no guess. */
	public void testAShareLinkIsAnsweredNone() throws Exception {
		_embeddings.put(C, mix(0.30, 0.20));
		Person[] named = annaAndBob(C);
		assertEquals(2, candidates(face(ELSEWHERE, C)).size());

		FakeResponse shared = get("/", "json", shareToken(), ASKED);
		assertEquals(200, shared.status());
		assertFalse("A share link is told nobody: " + shared.body(), shared.body().contains("candidates"));
		assertFalse(shared.body().contains(named[0].getId()));

		FakeResponse anonymous = get("/" + ELSEWHERE + "/", "json", null, ASKED);
		assertEquals(200, anonymous.status());
		assertFalse("Nor is a visitor: " + anonymous.body(), anonymous.body().contains("candidates"));
	}

	/** The guesses are derived and never stored, not even by a round trip through the application. */
	public void testASavedSidecarCarriesNone() throws Exception {
		_embeddings.put(C, mix(0.30, 0.20));
		annaAndBob(C);

		FakeResponse read = get("/" + ELSEWHERE + "/", "json", _adminToken, ASKED);
		assertTrue("The answer carries the guesses: " + read.body(), read.body().contains("\"candidates\":[{"));
		FakeResponse written = put("/" + ELSEWHERE + "/", read.body(), _adminToken);
		assertEquals(written.body(), 200, written.status());

		File sidecar = new File(_base.resolve(ELSEWHERE).toFile(), "index.json");
		assertTrue(sidecar.isFile());
		String stored = new String(Files.readAllBytes(sidecar.toPath()), StandardCharsets.UTF_8);
		assertFalse("No guess is stored: " + stored, stored.contains("candidates"));
		String decided = new String(Files.readAllBytes(new File(album(), "index.json").toPath()),
			StandardCharsets.UTF_8);
		assertFalse("Nor beside a decision: " + decided, decided.contains("candidates"));
	}

	/**
	 * The guesses are answered where they are asked for, and only there (issue #341): a plain listing
	 * carries the suggestion and judges nothing.
	 */
	public void testAPlainListingCarriesNoGuesses() throws Exception {
		_embeddings.put(C, mix(0.30, 0.20));
		annaAndBob(C);
		_servlet.faces().recognition().faceStore().settle();
		get("/" + ELSEWHERE + "/", "json", _adminToken);
		long judged = de.haumacher.imageServer.faces.Recognition.judgements();
		FakeResponse plain = get("/" + ELSEWHERE + "/", "json", _adminToken);
		assertEquals(plain.body(), 200, plain.status());
		assertFalse("No guesses: " + plain.body(), plain.body().contains("\"candidates\":[{"));
		assertEquals("Nothing judged for a listing of an album the store holds current.", judged,
			de.haumacher.imageServer.faces.Recognition.judgements());
		assertEquals(2, candidates(face(ELSEWHERE, C)).size());
	}

	// --- Helpers. ---

	/** The parameter that asks an answer for the guesses, see ImageServlet#CANDIDATES_PARAMETER. */
	static final Map<String, String> ASKED = Map.of(ImageServlet.CANDIDATES_PARAMETER, "true");

	/** The album at the given path with the guesses of its faces. */
	de.haumacher.imageServer.shared.model.AlbumInfo asked(String path) throws Exception {
		FakeResponse response = get(path, "json", _adminToken, ASKED);
		assertEquals(response.body(), 200, response.status());
		return (de.haumacher.imageServer.shared.model.AlbumInfo) de.haumacher.imageServer.shared.model.Resource
			.readResource(reader(response.body()));
	}

	/** Anna and Bob, each confirmed on their own portrait, and the given one in another album. */
	Person[] annaAndBob(String other) throws Exception {
		createSpace(A_ONE, B);
		addAlbum(ELSEWHERE, other);
		index();
		Person anna = created("Anna");
		Person bob = created("Bob");
		confirm(ALBUM, A_ONE, anna);
		confirm(ALBUM, B, bob);
		return new Person[] { anna, bob };
	}

	static List<String> candidates(FaceInfo face) {
		List<String> result = new ArrayList<>();
		for (FaceCandidate candidate : face.getCandidates()) {
			result.add(candidate.getPerson());
		}
		return result;
	}

	static String suggestion(FaceInfo face) {
		if (face.getState() != FaceState.UNDECIDED || face.isConfirmed()) {
			return "";
		}
		return face.getPerson();
	}

	FaceInfo face(String folder, String name) throws Exception {
		ImagePart image = image(asked("/" + folder + "/"), name);
		assertFalse("No face in '" + folder + "/" + name + "'.", image.getFaces().isEmpty());
		return image.getFaces().get(0);
	}

	private Person created(String name) throws Exception {
		FakeResponse response = post("/", "create-person", "{\"name\":\"" + name + "\"}", _adminToken);
		assertEquals(response.body(), 200, response.status());
		return Person.readPerson(reader(response.body()));
	}

	void confirm(String folder, String name, Person person) throws Exception {
		tag(folder, assignment(name, 0, person.getId(), "CONFIRMED"));
	}

	void tag(String folder, String... assignments) throws Exception {
		FakeResponse response = post("/" + folder + "/", "tag-faces",
			"{\"faces\":[" + String.join(",", assignments) + "]}", _adminToken);
		assertEquals(response.body(), 200, response.status());
	}

	static String assignment(String image, int face, String person, String state) {
		return "{\"image\":\"" + image + "\",\"face\":" + face + ",\"person\":\"" + person
			+ "\",\"state\":\"" + state + "\"}";
	}

	private String shareToken() throws Exception {
		FakeResponse response = post("/" + ELSEWHERE + "/", "share",
			"{\"label\":\"Look\",\"expires\":\"\",\"maxPrivacy\":0,\"minRating\":0,"
				+ "\"rights\":[{\"name\":\"view\"}]}", _adminToken);
		assertEquals(response.body(), 200, response.status());
		return ShareLinkCreated.readShareLinkCreated(reader(response.body())).getToken();
	}

	// --- The synthetic faces. ---

	private static float[] axis(int dimension) {
		float[] result = new float[DIMENSIONS];
		result[dimension] = 1;
		return result;
	}

	/** A face whose cosine similarity to Anna and to Bob is exactly the given one. */
	static float[] mix(double anna, double bob) {
		float[] result = new float[DIMENSIONS];
		result[ANNA] = (float) anna;
		result[BOB] = (float) bob;
		result[DIMENSIONS - 1] = (float) Math.sqrt(1 - anna * anna - bob * bob);
		return result;
	}
}
