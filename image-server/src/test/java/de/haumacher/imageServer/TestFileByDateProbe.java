/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.shared.model.CreateResult;
import de.haumacher.imageServer.shared.model.Placement;
import java.nio.file.Files;

/**
 * Probe of issue #330: filing a new album by its date composed with what was there before -- the
 * picker standing in the very year folder the album belongs to, a year folder that already holds
 * albums, and a second album following the first.
 */
@SuppressWarnings("javadoc")
public class TestFileByDateProbe extends TestFileByDate {

	public void testAskedInItsOwnYearFolderTheAlbumIsNotNestedIntoAnother() throws Exception {
		rule("", Placement.BY_YEAR);
		Files.createDirectories(_base.resolve("2026"));

		CreateResult result = create("/2026/2026-01-05 X", true, token());

		assertEquals("2026/2026-01-05 X", result.getPath());
		assertTrue(_base.resolve("2026/2026-01-05 X/index.json").toFile().exists());
		assertFalse("No year folder inside the year folder.", _base.resolve("2026/2026").toFile().exists());
	}

	public void testAYearFolderThatHoldsAlbumsKeepsThemAndTakesTheNewOne() throws Exception {
		rule("", Placement.BY_YEAR);
		Files.createDirectories(_base.resolve("2019"));
		create("/2026-03-01 First", false, token());
		byte[] first = Files.readAllBytes(_base.resolve("2026/2026-03-01 First/index.json"));

		CreateResult second = create("/2019/2026-01-05 X", true, token());
		CreateResult third = create("/2026/2026-03-01 First/../../2019/2026-07-07 Third", true, token());

		assertEquals("2026/2026-01-05 X", second.getPath());
		assertEquals("2026/2026-07-07 Third", third.getPath());
		assertTrue(java.util.Arrays.equals(first, Files.readAllBytes(_base.resolve("2026/2026-03-01 First/index.json"))));
		String listing = json("/2026/");
		assertTrue(listing.contains("2026-03-01 First"));
		assertTrue(listing.contains("2026-01-05 X"));
		assertTrue(listing.contains("2026-07-07 Third"));
		assertFalse(json("/2019/").contains("2026-"));
	}

	public void testAnAlbumOfTheYearAskedStaysThere() throws Exception {
		rule("", Placement.BY_YEAR);
		Files.createDirectories(_base.resolve("2019"));

		CreateResult result = create("/2019/2019-05-05 Old", true, token());

		assertEquals("2019/2019-05-05 Old", result.getPath());
		assertFalse(_base.resolve("2019/2019").toFile().exists());
	}
}
