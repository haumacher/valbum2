/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.shared.model.AlbumInfo;
import de.haumacher.imageServer.shared.model.FaceInfo;
import de.haumacher.imageServer.shared.model.FaceState;
import de.haumacher.imageServer.shared.model.ImagePart;
import de.haumacher.imageServer.shared.model.Person;
import java.util.List;

/**
 * Probe of issue #340: the guesses of a face composed with the decisions made about it -- one
 * taken back, the best guess rejected, the face ignored.
 */
@SuppressWarnings("javadoc")
public class TestFaceCandidatesProbe extends TestFaceCandidates {

	public void testADecisionTakenBackBringsTheGuessesBackInOrder() throws Exception {
		_embeddings.put(C, mix(0.40, 0.50));
		Person[] named = annaAndBob(C);
		List<String> before = candidates(face(ELSEWHERE, C));
		assertEquals(List.of(named[1].getId(), named[0].getId()), before);

		confirm(ELSEWHERE, C, named[0]);
		assertEquals(List.of(), candidates(face(ELSEWHERE, C)));

		tag(ELSEWHERE, assignment(C, 0, "", "UNDECIDED"));
		FaceInfo again = face(ELSEWHERE, C);
		assertEquals(FaceState.UNDECIDED, again.getState());
		assertEquals("As they were before anybody decided.", before, candidates(again));
	}

	public void testTheBestGuessRejectedIsNeitherSuggestedNorGuessedAgain() throws Exception {
		_embeddings.put(C, mix(0.95, 0.10));
		Person[] named = annaAndBob(C);
		assertEquals(named[0].getId(), suggestion(face(ELSEWHERE, C)));

		tag(ELSEWHERE, assignment(C, 0, named[0].getId(), "REJECTED"));

		FaceInfo face = face(ELSEWHERE, C);
		assertEquals("Not Anna: Bob is the only guess left.", List.of(named[1].getId()), candidates(face));
		assertFalse("And she is not suggested once more.", named[0].getId().equals(suggestion(face)));
	}

	public void testAnIgnoredFaceIsGuessedNobody() throws Exception {
		_embeddings.put(C, mix(0.40, 0.50));
		annaAndBob(C);

		tag(ELSEWHERE, assignment(C, 0, "", "NOT_A_FACE"));

		AlbumInfo album = album("/" + ELSEWHERE + "/", _adminToken);
		ImagePart image = image(album, C);
		for (FaceInfo face : image.getFaces()) {
			assertEquals("An ignored face has no guesses.", List.of(), candidates(face));
			assertEquals(FaceState.NOT_A_FACE, face.getState());
		}
	}
}
