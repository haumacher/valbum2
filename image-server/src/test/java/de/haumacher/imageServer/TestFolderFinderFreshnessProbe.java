/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.TestImageServletPut.FakeResponse;
import de.haumacher.imageServer.shared.model.FolderMatches;
import jakarta.servlet.http.HttpServletResponse;
import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;

/**
 * Probe of issue #329: the level carried with a suggestion and the suggestion itself, composed with
 * changes made after the finder answered once from memory -- an album created in the level, the
 * suggested album deleted, and photographs of another day saved into an album.
 */
@SuppressWarnings("javadoc")
public class TestFolderFinderFreshnessProbe extends TestFolderFinderFreshness {

	public void testTheCarriedLevelShowsAnAlbumCreatedAfterItWasAnsweredOnce() throws Exception {
		started();
		FolderMatches first = near(day(2023, 8, 10), null, SharingFixture.ALICE);
		assertEquals(Arrays.asList(OSTSEE), paths(first));
		assertFalse(json(first.getListing()).contains("Ruegen"));

		FakeResponse created = put("/2023/2023-09-01 Ruegen/", "[\"AlbumInfo\",{\"title\":\"Ruegen\",\"parts\":[]}]",
			SharingFixture.ALICE);
		assertEquals(created.body(), HttpServletResponse.SC_OK, created.status());

		FolderMatches second = near(day(2023, 8, 10), null, SharingFixture.ALICE);
		assertEquals(Arrays.asList(OSTSEE), paths(second));
		assertTrue("The level carried is the level as it is now.", json(second.getListing()).contains("Ruegen"));
		assertEquals(listingJson("/2023/", SharingFixture.ALICE), json(second.getListing()));
	}

	public void testADeletedAlbumIsNeitherSuggestedNorInTheCarriedLevel() throws Exception {
		started();
		assertEquals(Arrays.asList(OSTSEE), paths(near(day(2023, 8, 10), null, SharingFixture.ALICE)));

		Map<String, String> parameters = new HashMap<>();
		parameters.put("action", "delete");
		FakeResponse deleted = post("/2023/", "{\"target\":\"\",\"names\":[{\"name\":\"2023-08-10 Ostsee\"}]}",
			SharingFixture.ALICE, parameters);
		assertEquals(deleted.body(), HttpServletResponse.SC_OK, deleted.status());

		FolderMatches after = near(day(2023, 8, 10), null, SharingFixture.ALICE);
		assertFalse(paths(after).contains(OSTSEE));
		if (after.getListing() != null) {
			assertFalse(json(after.getListing()).contains("Ostsee"));
		}
	}

	public void testPhotographsOfAnotherDaySavedIntoAnAlbumMoveItsSpan() throws Exception {
		started();
		assertEquals(Arrays.asList(FASCHING), paths(near(day(2022, 2, 2), null, SharingFixture.ALICE)));
		// Bromberg has no date at all: nothing suggests it for a day of 2019.
		assertFalse(paths(near(day(2019, 6, 1), null, SharingFixture.ALICE)).contains(BROMBERG));

		FakeResponse saved = put("/" + BROMBERG + "/",
			"[\"AlbumInfo\",{\"title\":\"Bromberg\",\"parts\":[" + part("b.jpg", day(2019, 6, 1)) + "]}]",
			SharingFixture.ALICE);
		assertEquals(saved.body(), HttpServletResponse.SC_OK, saved.status());

		assertEquals(Arrays.asList(BROMBERG), paths(near(day(2019, 6, 1), null, SharingFixture.ALICE)));
		assertEquals(Arrays.asList(FASCHING), paths(near(day(2022, 2, 2), null, SharingFixture.ALICE)));
	}
}
