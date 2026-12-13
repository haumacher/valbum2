/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.faces.PeopleStore;
import de.haumacher.imageServer.faces.Recognition;
import de.haumacher.imageServer.faces.Recognition.Assignment;
import de.haumacher.imageServer.faces.Recognition.Match;
import de.haumacher.imageServer.faces.Recognition.Prototype;
import java.io.File;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashSet;
import java.util.List;
import java.util.Random;
import java.util.Set;
import java.util.stream.Stream;
import junit.framework.TestCase;

/**
 * The faces of one photograph judged together, see issue #342: in one photograph every person is
 * at most once.
 *
 * <p>
 * With numbers instead of photographs, as {@link TestRecognition}: every person has one prototype
 * on an axis of their own, so the similarity of a face to a person is exactly the component the
 * test writes into the face.
 * </p>
 */
@SuppressWarnings("javadoc")
public class TestPhotographAssignment extends TestCase {

	private static final int DIMENSIONS = 128;

	private static final int ANNA = 0;

	private static final int ANNIE = 1;

	private static final int BOB = 2;

	private Path _base;

	@Override
	protected void tearDown() throws Exception {
		if (_base != null) {
			try (Stream<Path> files = Files.walk(_base)) {
				files.sorted(Comparator.reverseOrder()).map(Path::toFile).forEach(File::delete);
			}
			_base = null;
		}
		super.tearDown();
	}

	/** Two faces both nearest to Anna: the nearer one is suggested Anna, the other is not. */
	public void testTheMoreSimilarFaceWins() {
		Match match = annaAnnieBob();
		float[] nearer = face(0.90, 0, 0.10);
		float[] farther = face(0.70, 0, 0.20);
		assertEquals("Each alone would be Anna.", "anna", match.personOf(farther));

		List<Assignment> result = match.assign(List.of(farther, nearer), Set.of());
		assertEquals("", result.get(0).getPerson());
		assertEquals("anna", result.get(1).getPerson());
		assertEquals("Anna is a candidate of the nearer face only.", List.of("bob", "annie"),
			result.get(0).getCandidates());
		assertEquals(List.of("anna"), result.get(1).getCandidates());
	}

	/**
	 * The loser moves on: its second-best person above the threshold is suggested, although alone it
	 * had no suggestion (inside the margin of Anna and Annie).
	 */
	public void testTheLoserMovesOnToItsNextPerson() {
		Match match = annaAnnieBob();
		float[] anna = face(0.90, 0.30, 0.10);
		float[] between = face(0.62, 0.60, 0.20);
		assertEquals("Alone, a coin.", "", match.personOf(between));

		List<Assignment> result = match.assign(List.of(anna, between), Set.of());
		assertEquals("anna", result.get(0).getPerson());
		assertEquals("annie", result.get(1).getPerson());
		assertEquals(List.of("anna"), result.get(0).getCandidates());
		assertEquals("The suggestion first.", List.of("annie", "bob"), result.get(1).getCandidates());
	}

	/** A person confirmed on another face is neither suggested nor a candidate. */
	public void testAConfirmedPersonBlocks() {
		Match match = annaAnnieBob();
		float[] onlyAnna = face(0.90, 0, 0.10);
		assertEquals("Elsewhere the face is Anna.", "anna", match.assign(List.of(onlyAnna), Set.of()).get(0).getPerson());

		Assignment beside = match.assign(List.of(onlyAnna), Set.of("anna")).get(0);
		assertEquals("Beside a confirmed Anna it is nobody.", "", beside.getPerson());
		assertEquals("And she is no candidate.", List.of("bob", "annie"), beside.getCandidates());

		Assignment next = match.assign(List.of(face(0.70, 0.60, 0.10)), Set.of("anna")).get(0);
		assertEquals("The next person is judged on its own.", "annie", next.getPerson());
	}

	/** Three faces and two persons: nobody twice, the third face without a suggestion. */
	public void testMoreFacesThanPersons() {
		Match match = matcher(new Prototype("anna", axis(ANNA)), new Prototype("bob", axis(BOB)));
		List<Assignment> result = match.assign(List.of(face(0.90, 0, 0.40), face(0.40, 0, 0.85), face(0.70, 0, 0.60),
			face(0.65, 0, 0.10)), Set.of());
		assertEquals("anna", result.get(0).getPerson());
		assertEquals("bob", result.get(1).getPerson());
		assertEquals("", result.get(2).getPerson());
		assertEquals("", result.get(3).getPerson());
		assertEquals("Both persons are someone else's.", List.of(), result.get(2).getCandidates());
		assertEquals(List.of(), result.get(3).getCandidates());
	}

	/** A face alone is answered exactly what personOf and candidatesOf answer. */
	public void testASingleFaceIsTheRuleOfOne() {
		Random random = new Random(7);
		List<Prototype> prototypes = new ArrayList<>();
		for (int n = 0; n < 200; n++) {
			prototypes.add(new Prototype("person-" + (n % 20), random(random)));
		}
		// Some faces near a prototype, so that suggestions occur, and some anywhere.
		Match match = matcher(prototypes.toArray(new Prototype[0]));
		for (int n = 0; n < 300; n++) {
			float[] face = n % 2 == 0 ? near(prototypes.get(n % 200).getEmbedding(), random) : random(random);
			for (int count = 0; count <= 3; count++) {
				Assignment one = match.assign(List.of(face), Set.of(), count).get(0);
				assertEquals(match.personOf(face), one.getPerson());
				assertEquals(match.candidatesOf(face, Set.of(), count), one.getCandidates());
			}
		}
	}

	/** Candidates never repeat a person, never name a confirmed one, and start with the suggestion. */
	public void testCandidatesNeverRepeatAPerson() {
		Random random = new Random(11);
		List<Prototype> prototypes = new ArrayList<>();
		for (int n = 0; n < 60; n++) {
			prototypes.add(new Prototype("person-" + (n % 6), random(random)));
		}
		Match match = matcher(prototypes.toArray(new Prototype[0]));
		int suggestions = 0;
		for (int photograph = 0; photograph < 200; photograph++) {
			List<float[]> faces = new ArrayList<>();
			int count = 1 + random.nextInt(5);
			for (int n = 0; n < count; n++) {
				faces.add(near(prototypes.get(random.nextInt(prototypes.size())).getEmbedding(), random));
			}
			Set<String> taken = random.nextBoolean() ? Set.of("person-" + random.nextInt(6)) : Set.of();
			Set<String> seen = new HashSet<>();
			Set<String> suggested = new HashSet<>();
			for (Assignment assignment : match.assign(faces, taken)) {
				for (String candidate : assignment.getCandidates()) {
					assertTrue("Twice in one photograph: " + candidate, seen.add(candidate));
					assertFalse("Confirmed beside: " + candidate, taken.contains(candidate));
				}
				if (!assignment.getPerson().isEmpty()) {
					suggestions++;
					assertTrue(suggested.add(assignment.getPerson()));
					assertEquals(assignment.getPerson(), assignment.getCandidates().get(0));
				}
			}
		}
		assertTrue("The test reaches the suggestion at all.", suggestions > 0);
	}

	/** The order of the faces in the input does not change who gets whom. */
	public void testTheOrderOfTheFacesDoesNotMatter() {
		Match match = annaAnnieBob();
		float[] a = face(0.90, 0.30, 0.10);
		float[] b = face(0.62, 0.60, 0.20);
		float[] c = face(0.20, 0.10, 0.70);
		float[] d = face(0.60, 0.50, 0.40);
		List<float[]> faces = List.of(a, b, c, d);
		List<Assignment> reference = match.assign(faces, Set.of());
		int[][] orders = { { 3, 2, 1, 0 }, { 1, 3, 0, 2 }, { 2, 0, 3, 1 } };
		for (int[] order : orders) {
			List<float[]> permuted = new ArrayList<>();
			for (int n : order) {
				permuted.add(faces.get(n));
			}
			List<Assignment> result = match.assign(permuted, Set.of());
			for (int n = 0; n < order.length; n++) {
				assertEquals(reference.get(order[n]).toString(), result.get(n).toString());
			}
		}
		assertEquals("anna", reference.get(0).getPerson());
		assertEquals("annie", reference.get(1).getPerson());
		assertEquals("bob", reference.get(2).getPerson());
		assertEquals("", reference.get(3).getPerson());
	}

	/** The same input in the same order gives the same output, ties included. */
	public void testDeterminism() {
		Match match = annaAnnieBob();
		// Two identical faces: a tie, broken by the face number.
		float[] same = face(0.90, 0.10, 0.10);
		List<Assignment> first = match.assign(List.of(same, same), Set.of());
		List<Assignment> second = match.assign(List.of(same, same), Set.of());
		assertEquals(first.toString(), second.toString());
		assertEquals("anna", first.get(0).getPerson());
		assertEquals("", first.get(1).getPerson());
	}

	/** Merged persons are one: Anna and her merged alias are never both suggested, nor both guessed. */
	public void testMergedPersonsCountAsOne() throws Exception {
		_base = Files.createTempDirectory("valbum-assignment");
		Files.createDirectories(_base.resolve(de.haumacher.imageServer.auth.UserStore.DIRECTORY_NAME));
		PeopleStore people = new PeopleStore(_base);
		PeopleStore.Entry anna = people.create("Anna", "user:haui");
		PeopleStore.Entry annie = people.create("Annie", "user:haui");
		PeopleStore.Entry bob = people.create("Bob", "user:haui");
		Recognition recognition = new Recognition();
		recognition.put(new File("/x"), List.of(new Prototype(anna.getId(), axis(ANNA)),
			new Prototype(annie.getId(), axis(ANNIE)), new Prototype(bob.getId(), axis(BOB))));
		float[] likeAnna = face(0.90, 0.10, 0.10);
		float[] likeAnnie = face(0.10, 0.85, 0.20);

		List<Assignment> before = recognition.matcher(people).assign(List.of(likeAnna, likeAnnie), Set.of());
		assertEquals(anna.getId(), before.get(0).getPerson());
		assertEquals(annie.getId(), before.get(1).getPerson());

		people.merge(anna.getId(), annie.getId());
		Match merged = recognition.matcher(people);
		List<Assignment> after = merged.assign(List.of(likeAnna, likeAnnie), Set.of());
		assertEquals(anna.getId(), after.get(0).getPerson());
		assertEquals("Annie is Anna now, and Anna is taken.", "", after.get(1).getPerson());
		assertEquals(List.of(bob.getId()), after.get(1).getCandidates());

		Assignment beside = merged.assign(List.of(likeAnnie), Set.of(anna.getId())).get(0);
		assertEquals("A confirmed Anna blocks her merged alias.", "", beside.getPerson());
		assertEquals(List.of(bob.getId()), beside.getCandidates());
	}

	/** A face with nothing to compare gets nothing and takes nobody from the others. */
	public void testNothingToCompare() {
		Match match = annaAnnieBob();
		List<Assignment> result = match.assign(List.of(new float[0], face(0.90, 0, 0)), Set.of());
		assertEquals("", result.get(0).getPerson());
		assertEquals(List.of(), result.get(0).getCandidates());
		assertEquals("anna", result.get(1).getPerson());
		assertEquals(List.of(), Match.NONE.assign(List.of(face(0.9, 0, 0)), Set.of()).get(0).getCandidates());
		assertEquals(List.of(), match.assign(List.of(), Set.of()));
	}

	// --- Helpers. ---

	private static Match annaAnnieBob() {
		return matcher(new Prototype("anna", axis(ANNA)), new Prototype("annie", axis(ANNIE)),
			new Prototype("bob", axis(BOB)));
	}

	private static Match matcher(Prototype... prototypes) {
		Recognition recognition = new Recognition();
		recognition.put(new File("/x"), List.of(prototypes));
		return recognition.matcher(null);
	}

	private static float[] axis(int dimension) {
		float[] result = new float[DIMENSIONS];
		result[dimension] = 1;
		return result;
	}

	/** A face whose similarity to Anna, Annie and Bob is exactly the given one. */
	private static float[] face(double anna, double annie, double bob) {
		float[] result = new float[DIMENSIONS];
		result[ANNA] = (float) anna;
		result[ANNIE] = (float) annie;
		result[BOB] = (float) bob;
		result[DIMENSIONS - 1] = (float) Math.sqrt(1 - anna * anna - annie * annie - bob * bob);
		return result;
	}

	private static float[] random(Random random) {
		float[] result = new float[DIMENSIONS];
		for (int n = 0; n < DIMENSIONS; n++) {
			result[n] = (float) random.nextGaussian();
		}
		return result;
	}

	/** A face close to the given one: the same direction with a little noise. */
	private static float[] near(float[] embedding, Random random) {
		double norm = 0;
		for (float value : embedding) {
			norm += value * value;
		}
		norm = Math.sqrt(norm);
		float[] result = new float[embedding.length];
		for (int n = 0; n < embedding.length; n++) {
			result[n] = (float) (embedding[n] / norm + 0.06 * random.nextGaussian());
		}
		return result;
	}
}
