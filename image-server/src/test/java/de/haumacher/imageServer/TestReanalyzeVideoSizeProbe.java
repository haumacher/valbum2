/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.TestImageServletPut.FakeResponse;
import de.haumacher.imageServer.shared.model.AlbumInfo;
import de.haumacher.imageServer.shared.model.AlbumPart;
import de.haumacher.imageServer.shared.model.ImagePart;
import de.haumacher.imageServer.shared.model.ReanalyzeResult;
import jakarta.servlet.http.HttpServletResponse;
import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Probe of issue #334: the size of a video corrected by re-reading, composed with what a sidecar
 * may hold besides -- no size at all, several videos beside a photograph, and a video the author
 * turned after it was corrected.
 */
@SuppressWarnings("javadoc")
public class TestReanalyzeVideoSizeProbe extends ShareTestCase {

	private static final String TRIP = "Travel/2019/2019-06-01 Trip";

	public void testAVideoStoredWithoutASizeGetsTheOneShown() throws Exception {
		TestReanalyzeVideoSize.portraitMp4(file("clip.mp4"));
		sidecar(video("clip.mp4", 0, 0, ""));

		ReanalyzeResult result = reanalyze();

		assertEquals(1, result.getFilled());
		ImagePart written = image("clip.mp4");
		assertEquals(120, written.getWidth());
		assertEquals(160, written.getHeight());
	}

	public void testEveryWrongVideoOfAnAlbumCountsAndThePhotographBetweenStays() throws Exception {
		TestReanalyzeVideoSize.portraitMp4(file("a.mp4"));
		TestReanalyzeVideoSize.portraitMp4(file("c.mp4"));
		sidecar(video("a.mp4", 160, 120, "\"camera\":\"x\",\"location\":{\"latitude\":1.0,\"longitude\":2.0}") + ","
			+ "[\"ImagePart\",{\"name\":\"gone.jpg\",\"kind\":\"IMAGE\",\"width\":7,\"height\":9,\"camera\":\"x\","
			+ "\"location\":{\"latitude\":1.0,\"longitude\":2.0}}]," + video("c.mp4", 160, 120,
				"\"camera\":\"x\",\"location\":{\"latitude\":1.0,\"longitude\":2.0}"));

		ReanalyzeResult result = reanalyze();

		assertEquals(2, result.getFilled());
		assertEquals(1, result.getAlbums());
		assertEquals(160, image("a.mp4").getHeight());
		assertEquals(160, image("c.mp4").getHeight());
		assertEquals("A photograph whose file is gone keeps what the sidecar says.", 7, image("gone.jpg").getWidth());
		assertEquals(9, image("gone.jpg").getHeight());
		List<AlbumPart> parts = onDisk().getParts();
		assertEquals("The order of the album is kept.", "gone.jpg", ((ImagePart) parts.get(1)).getName());
	}

	public void testAVideoTurnedAfterItWasCorrectedIsLeftAsTurned() throws Exception {
		TestReanalyzeVideoSize.portraitMp4(file("clip.mp4"));
		sidecar(video("clip.mp4", 160, 120, ""));
		assertEquals(1, reanalyze().getFilled());

		// The author turns it in the app: the orientation is stored beside the corrected size.
		sidecar(video("clip.mp4", 120, 160,
			"\"orientation\":\"ROT_R\",\"camera\":\"x\",\"location\":{\"latitude\":1.0,\"longitude\":2.0}"));
		byte[] turned = Files.readAllBytes(_base.resolve(TRIP).resolve("index.json"));

		ReanalyzeResult again = reanalyze();

		assertEquals(0, again.getFilled());
		assertTrue(Arrays.equals(turned, Files.readAllBytes(_base.resolve(TRIP).resolve("index.json"))));
	}

	private ReanalyzeResult reanalyze() throws Exception {
		Map<String, String> parameters = new HashMap<>();
		parameters.put("action", "reanalyze");
		FakeResponse response = post("/" + TRIP + "/", "{}", SharingFixture.ALICE, parameters);
		assertEquals(body(response), HttpServletResponse.SC_OK, response.status());
		return ReanalyzeResult.readReanalyzeResult(reader(body(response)));
	}

	private static String video(String name, int width, int height, String more) {
		return "[\"ImagePart\",{\"name\":\"" + name + "\",\"kind\":\"VIDEO\",\"width\":" + width + ",\"height\":"
			+ height + (more.isEmpty() ? "" : "," + more) + "}]";
	}

	private void sidecar(String parts) throws Exception {
		Path folder = _base.resolve(TRIP);
		Files.createDirectories(folder);
		Files.write(folder.resolve("index.json"),
			("[\"AlbumInfo\",{\"title\":\"Trip\",\"parts\":[" + parts + "]}]").getBytes(StandardCharsets.UTF_8));
	}

	private File file(String name) throws Exception {
		Path folder = _base.resolve(TRIP);
		Files.createDirectories(folder);
		return folder.resolve(name).toFile();
	}

	private AlbumInfo onDisk() throws Exception {
		return (AlbumInfo) de.haumacher.imageServer.shared.model.Resource.readResource(
			reader(Files.readString(_base.resolve(TRIP).resolve("index.json"), StandardCharsets.UTF_8)));
	}

	private ImagePart image(String name) throws Exception {
		for (AlbumPart part : onDisk().getParts()) {
			if (part instanceof ImagePart && ((ImagePart) part).getName().equals(name)) {
				return (ImagePart) part;
			}
		}
		throw new AssertionError("No part " + name);
	}
}
