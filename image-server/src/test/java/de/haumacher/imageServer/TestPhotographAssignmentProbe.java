/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.faces.Recognition;
import de.haumacher.imageServer.faces.Recognition.Assignment;
import de.haumacher.imageServer.faces.Recognition.Match;
import de.haumacher.imageServer.faces.Recognition.Prototype;
import java.io.File;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashSet;
import java.util.List;
import java.util.Random;
import java.util.Set;
import junit.framework.TestCase;

/**
 * Probe of issue #342: over many random photographs, whoever a face is suggested is whom the rule
 * of one face would suggest once the persons of the other faces are taken, and no order of the
 * faces changes who gets whom.
 */
@SuppressWarnings("javadoc")
public class TestPhotographAssignmentProbe extends TestCase {

	private static final int DIMENSIONS = 128;

	public void testASuggestionIsTheRuleOfOneFaceOnceTheOthersAreTaken() {
		Random random = new Random(342);
		List<Prototype> prototypes = prototypes(random);
		Match match = matcher(prototypes);
		int checked = 0;
		for (int photograph = 0; photograph < 300; photograph++) {
			List<float[]> faces = faces(random, prototypes);
			Set<String> taken = random.nextInt(3) == 0 ? Set.of("person-" + random.nextInt(6)) : Set.of();
			List<Assignment> result = match.assign(faces, taken);
			assertEquals(faces.size(), result.size());
			for (int n = 0; n < faces.size(); n++) {
				String person = result.get(n).getPerson();
				if (person.isEmpty()) {
					continue;
				}
				Set<String> others = new HashSet<>(taken);
				for (int k = 0; k < faces.size(); k++) {
					if (k != n && !result.get(k).getPerson().isEmpty()) {
						others.add(result.get(k).getPerson());
					}
				}
				assertFalse("A taken person is suggested.", others.contains(person));
				List<Assignment> alone = match.assign(List.of(faces.get(n)), others);
				assertEquals("Alone, with the others' persons taken, the face is suggested the same.", person,
					alone.get(0).getPerson());
				checked++;
			}
		}
		assertTrue("The probe reaches suggestions: " + checked, checked > 100);
	}

	public void testNoOrderOfTheFacesChangesWhoGetsWhom() {
		Random random = new Random(7);
		List<Prototype> prototypes = prototypes(random);
		Match match = matcher(prototypes);
		for (int photograph = 0; photograph < 200; photograph++) {
			List<float[]> faces = faces(random, prototypes);
			List<Assignment> reference = match.assign(faces, Set.of());
			List<Integer> order = new ArrayList<>();
			for (int n = 0; n < faces.size(); n++) {
				order.add(n);
			}
			Collections.shuffle(order, random);
			List<float[]> permuted = new ArrayList<>();
			for (int n : order) {
				permuted.add(faces.get(n));
			}
			List<Assignment> result = match.assign(permuted, Set.of());
			for (int n = 0; n < order.size(); n++) {
				assertEquals("Photograph " + photograph + ", face " + order.get(n),
					reference.get(order.get(n)).getPerson(), result.get(n).getPerson());
				assertEquals(new HashSet<>(reference.get(order.get(n)).getCandidates()),
					new HashSet<>(result.get(n).getCandidates()));
			}
		}
	}

	private static List<Prototype> prototypes(Random random) {
		List<Prototype> result = new ArrayList<>();
		for (int n = 0; n < 60; n++) {
			result.add(new Prototype("person-" + (n % 6), random(random)));
		}
		return result;
	}

	private static List<float[]> faces(Random random, List<Prototype> prototypes) {
		List<float[]> faces = new ArrayList<>();
		int count = 1 + random.nextInt(5);
		for (int n = 0; n < count; n++) {
			faces.add(near(prototypes.get(random.nextInt(prototypes.size())).getEmbedding(), random));
		}
		return faces;
	}

	private static Match matcher(List<Prototype> prototypes) {
		Recognition recognition = new Recognition();
		recognition.put(new File("/x"), prototypes);
		return recognition.matcher(null);
	}

	private static float[] random(Random random) {
		float[] result = new float[DIMENSIONS];
		for (int n = 0; n < DIMENSIONS; n++) {
			result[n] = (float) random.nextGaussian();
		}
		return result;
	}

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
