/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer.faces;

import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashSet;
import java.util.List;
import java.util.Set;

/**
 * Grouping the faces of one album into the people they most likely are, see issue #124.
 *
 * <p>
 * Agglomerative clustering with average linkage on the cosine similarity of the SFace embeddings,
 * stopped at the threshold the model was published with ({@value #THRESHOLD}): two groups are
 * joined while the average similarity between their faces is at least that, and the moment the
 * best remaining pair is below it nothing is joined any more. Average linkage rather than single
 * linkage, because a single lucky pair would otherwise chain two people into one group and the
 * chain cannot be undone.
 * </p>
 *
 * <p>
 * Per album and not per space: one album is one occasion, the faces in it are few and the same
 * people recur, so the grouping is both cheap and unusually reliable there. Recognising a person
 * across the whole space is issue #127, and pinning a name to a group is issue #125 — this is
 * cache, and a group identifier says &quot;these are most likely the same person&quot; and nothing
 * about who that is.
 * </p>
 *
 * <p>
 * The identifiers are assigned deterministically — the largest group first, ties broken by the
 * first face in it — so the same set of faces in the same order is always grouped the same way. A
 * face that arrives later may renumber them, which is why nothing outside the cache ever keeps a
 * group identifier.
 * </p>
 *
 * @author <a href="mailto:haui@haumacher.de">Bernhard Haumacher</a>
 */
public final class Clustering {

	/**
	 * How similar two faces have to be to be the same person.
	 *
	 * <p>
	 * The cosine threshold SFace is published with (OpenCV's own sample uses the same number).
	 * </p>
	 */
	public static final double THRESHOLD = 0.363;

	private Clustering() {
		// Static utility.
	}

	/**
	 * Groups every face of the given album's cache, two faces of the same photograph never in one
	 * group, and marks the cache to be written (issue #342).
	 *
	 * <p>
	 * The photograph of a face is the hash of the file it was found in, which is what the cache is
	 * keyed by; the faces are taken in the order of {@link FaceCache#allFaces()}.
	 * </p>
	 */
	public static void cluster(FaceCache cache) {
		List<FaceCache.Face> faces = new ArrayList<>();
		List<String> photographs = new ArrayList<>();
		for (String hash : cache.hashes()) {
			for (FaceCache.Face face : cache.facesOf(hash)) {
				faces.add(face);
				photographs.add(hash);
			}
		}
		cluster(faces, photographs);
		cache.clustered();
	}

	/**
	 * Whether a group of the given cache holds two faces of the same photograph — one grouped before
	 * issue #342 — so that the album has to be grouped again.
	 */
	public static boolean joinsAPhotograph(FaceCache cache) {
		for (String hash : cache.hashes()) {
			Set<String> seen = new HashSet<>();
			for (FaceCache.Face face : cache.facesOf(hash)) {
				String cluster = face.getCluster();
				if (cluster != null && !cluster.isEmpty() && !seen.add(cluster)) {
					return true;
				}
			}
		}
		return false;
	}

	/**
	 * Puts every face into a group and writes the group's identifier on it, without regard to which
	 * photograph a face is in.
	 *
	 * @param faces
	 *        Every face of one album, in a stable order.
	 */
	public static void cluster(List<FaceCache.Face> faces) {
		cluster(faces, null);
	}

	/**
	 * Puts every face into a group and writes the group's identifier on it; two faces of the same
	 * photograph are never in one group (issue #342).
	 *
	 * <p>
	 * In one photograph every person is at most once, so a pair of groups that holds faces of the
	 * same photograph is never joined, however alike they are: a cannot-link constraint in the
	 * average-linkage loop. The pair is skipped and the next best one is joined instead.
	 * </p>
	 *
	 * @param faces
	 *        Every face of one album, in a stable order.
	 * @param photographs
	 *        Per face, in the same order, the photograph it is in (the hash of the file); a
	 *        <code>null</code> list or entry constrains nothing.
	 */
	public static void cluster(List<FaceCache.Face> faces, List<String> photographs) {
		int count = faces.size();
		double[][] similarity = new double[count][count];
		for (int i = 0; i < count; i++) {
			for (int j = i + 1; j < count; j++) {
				double value = cosine(faces.get(i).getEmbedding(), faces.get(j).getEmbedding());
				similarity[i][j] = value;
				similarity[j][i] = value;
			}
		}

		List<List<Integer>> groups = new ArrayList<>();
		List<Set<String>> pictures = new ArrayList<>();
		for (int n = 0; n < count; n++) {
			List<Integer> group = new ArrayList<>();
			group.add(Integer.valueOf(n));
			groups.add(group);
			Set<String> in = new HashSet<>();
			String photograph = photographs == null ? null : photographs.get(n);
			if (photograph != null) {
				in.add(photograph);
			}
			pictures.add(in);
		}

		for (;;) {
			int bestLeft = -1;
			int bestRight = -1;
			double best = THRESHOLD;
			for (int i = 0; i < groups.size(); i++) {
				for (int j = i + 1; j < groups.size(); j++) {
					if (!Collections.disjoint(pictures.get(i), pictures.get(j))) {
						// Two faces of one photograph are two persons.
						continue;
					}
					double average = average(similarity, groups.get(i), groups.get(j));
					if (average >= best) {
						best = average;
						bestLeft = i;
						bestRight = j;
					}
				}
			}
			if (bestLeft < 0) {
				break;
			}
			groups.get(bestLeft).addAll(groups.get(bestRight));
			groups.remove(bestRight);
			pictures.get(bestLeft).addAll(pictures.get(bestRight));
			pictures.remove(bestRight);
		}

		// The largest group first, ties broken by the first face in it: the same faces always
		// produce the same identifiers.
		groups.sort(Comparator
			.comparingInt((List<Integer> group) -> -group.size())
			.thenComparingInt(group -> group.stream().mapToInt(Integer::intValue).min().orElse(0)));

		for (int n = 0; n < groups.size(); n++) {
			String name = "c" + (n + 1);
			for (Integer member : groups.get(n)) {
				faces.get(member.intValue()).setCluster(name);
			}
		}
	}

	/** The average similarity between the faces of two groups. */
	private static double average(double[][] similarity, List<Integer> left, List<Integer> right) {
		double sum = 0;
		for (Integer one : left) {
			for (Integer other : right) {
				sum += similarity[one.intValue()][other.intValue()];
			}
		}
		return sum / (left.size() * right.size());
	}

	/**
	 * The cosine similarity of two embeddings, <code>-1</code> where there is nothing to compare.
	 *
	 * <p>
	 * Never a match: a face without an embedding stays a group of its own rather than joining an
	 * arbitrary one.
	 * </p>
	 */
	public static double cosine(float[] left, float[] right) {
		if (left == null || right == null || left.length == 0 || left.length != right.length) {
			return -1;
		}
		double dot = 0;
		double leftNorm = 0;
		double rightNorm = 0;
		for (int n = 0; n < left.length; n++) {
			dot += ((double) left[n]) * right[n];
			leftNorm += ((double) left[n]) * left[n];
			rightNorm += ((double) right[n]) * right[n];
		}
		if (leftNorm <= 0 || rightNorm <= 0) {
			return -1;
		}
		return dot / (Math.sqrt(leftNorm) * Math.sqrt(rightNorm));
	}
}
