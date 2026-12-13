/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.TestImageServletPut.FakeResponse;
import de.haumacher.imageServer.shared.model.AlbumInfo;
import de.haumacher.imageServer.shared.model.ImagePart;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;

/**
 * Probe of issue #336: an album in an old form of <code>index.json</code> changed by something
 * else than the app's save -- a photograph deleted, the details read again -- keeps its old file
 * and what the old file said, and a fresh server reads the result.
 */
@SuppressWarnings("javadoc")
public class TestLegacySidecarProbe extends TestLegacySidecar {

	private static final String TOKEN = SharingFixture.ALICE;

	public void testAPhotographDeletedFromAnOldFormAlbumKeepsTheOldFileAndTheRest() throws Exception {
		Path index = lake();
		byte[] old = Files.readAllBytes(index);
		assertEquals(200, get("/" + LAKE + "/", "json", TOKEN).status());

		Map<String, String> parameters = new HashMap<>();
		parameters.put("action", "delete");
		FakeResponse deleted =
			post("/" + LAKE + "/", "{\"target\":\"\",\"names\":[{\"name\":\"c.jpg\"}]}", TOKEN, parameters);
		assertEquals(deleted.body(), 200, deleted.status());

		String written = new String(Files.readAllBytes(index), StandardCharsets.UTF_8);
		assertTrue(written, written.startsWith("[\"AlbumInfo\","));
		assertTrue("The old file is kept by whatever writes the album first.",
			Arrays.equals(old, Files.readAllBytes(index.resolveSibling("index.json.old"))));

		AlbumInfo album = album(get("/" + LAKE + "/", "json", TOKEN));
		ImagePart boats = image(album, "a.jpg");
		assertNotNull(boats);
		assertEquals("What the old file said of the others is kept.", "Boats", boats.getComment());
		assertEquals(-1, boats.getRating());
		assertEquals(1, image(album, "b.jpg").getRating());
		assertEquals("Lake", album.getTitle());
		assertEquals("A weekend", album.getSubTitle());
	}

	public void testReadingTheDetailsAgainLosesNothingOfAnOldFormAlbum() throws Exception {
		Path index = lake();
		byte[] old = Files.readAllBytes(index);

		Map<String, String> parameters = new HashMap<>();
		parameters.put("action", "reanalyze");
		FakeResponse read = post("/" + LAKE + "/", "{}", TOKEN, parameters);
		assertEquals(read.body(), 200, read.status());

		// Whether it wrote or not: the old bytes are still somewhere, and the album says the same.
		Path kept = index.resolveSibling("index.json.old");
		byte[] now = Files.readAllBytes(index);
		assertTrue(Arrays.equals(old, now) || (Files.exists(kept) && Arrays.equals(old, Files.readAllBytes(kept))));
		AlbumInfo album = album(get("/" + LAKE + "/", "json", TOKEN));
		assertEquals("Sunset", image(album, "c.jpg").getComment());
		assertEquals(2, image(album, "c.jpg").getRating());
		assertEquals(-1, image(album, "a.jpg").getRating());
	}

	public void testAFreshServerReadsWhatTheFirstSaveWrote() throws Exception {
		Path index = lake();
		String before = get("/" + LAKE + "/", "json", TOKEN).body();
		assertEquals(200, put("/" + LAKE + "/", before, TOKEN).status());
		assertEquals(Arrays.asList("index.json", "index.json.old"), sidecars(LAKE));

		restartServer();
		servlet();
		record(LAKE);

		assertEquals(before, get("/" + LAKE + "/", "json", TOKEN).body());
		assertTrue(new String(Files.readAllBytes(index), StandardCharsets.UTF_8).startsWith("[\"AlbumInfo\","));
		assertEquals("A second file is never made of the old one.", Arrays.asList("index.json", "index.json.old"),
			sidecars(LAKE));
	}

	private Path lake() throws Exception {
		jpeg(LAKE, "c.jpg", 4, 3);
		jpeg(LAKE, "a.jpg", 3, 4);
		jpeg(LAKE, "b.jpg", 4, 3);
		Path index = sidecar(LAKE, "form2-fb6e193.json");
		servlet();
		record(LAKE);
		return index;
	}
}
