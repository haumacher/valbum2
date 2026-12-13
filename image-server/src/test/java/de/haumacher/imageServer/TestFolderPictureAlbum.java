/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.TestImageServletPut.FakeResponse;
import de.haumacher.imageServer.auth.Privacy;
import de.haumacher.imageServer.auth.Ratings;
import de.haumacher.imageServer.shared.model.FolderInfo;
import de.haumacher.imageServer.shared.model.ThumbnailInfo;
import jakarta.servlet.http.HttpServletResponse;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;

/**
 * Test case for the name of the album a folder's picture comes from, see issue #338: it travels
 * with the picture, and a caller who may not see the picture learns neither.
 *
 * <p>
 * The year <code>Years/2025</code> is shown by the photograph <code>members.jpg</code> of its
 * album <code>Lake</code>, which is for members only. Where the caller may not see that
 * photograph, the listing today shows the year with the folder icon (issue #110: a folder is shown
 * by the picture its author chose and by no other) — and then the album is not named either.
 * </p>
 *
 * @author <a href="mailto:haui@haumacher.de">Bernhard Haumacher</a>
 */
@SuppressWarnings("javadoc")
public class TestFolderPictureAlbum extends ShareTestCase {

	private static final String ALBUM_TITLE = "Lakeside";

	@Override
	protected void setUp() throws Exception {
		super.setUp();
		SharingFixture.album(_base, "Years/2025/2025-06-01 Lake", ALBUM_TITLE,
			"[\"ImagePart\",{\"name\":\"public.jpg\",\"width\":4,\"height\":3}],"
				+ "[\"ImagePart\",{\"name\":\"members.jpg\",\"width\":4,\"height\":3,\"privacy\":1}]",
			"public.jpg", "members.jpg");
		Path album = _base.resolve("Years/2025/2025-06-01 Lake/index.json");
		String sidecar = new String(Files.readAllBytes(album), StandardCharsets.UTF_8);
		Files.write(album, sidecar.replace("\"parts\":", "\"indexPicture\":{\"image\":\"members.jpg\",\"scale\":1.0},"
			+ "\"parts\":").getBytes(StandardCharsets.UTF_8));
		Files.write(_base.resolve("Years/2025/index.json"),
			"[\"ListingInfo\",{\"title\":\"2025\",\"index\":\"2025-06-01 Lake\"}]".getBytes(StandardCharsets.UTF_8));
		Files.write(_base.resolve("Years/index.json"),
			"[\"ListingInfo\",{\"title\":\"Years\"}]".getBytes(StandardCharsets.UTF_8));
	}

	public void testAMemberWhoSeesThePictureIsToldTheAlbum() throws Exception {
		ThumbnailInfo cover = year("/Years/", SharingFixture.DAVE).getIndexPicture();
		assertEquals("2025-06-01 Lake/members.jpg", cover.getImage());
		assertEquals(ALBUM_TITLE, cover.getAlbum());
	}

	public void testAMemberWithLowerClearanceLearnsNeitherPictureNorName() throws Exception {
		FakeResponse response = get("/Years/", "json", SharingFixture.EVE);
		assertEquals(response.body(), HttpServletResponse.SC_OK, response.status());
		FolderInfo year = entry(listing(response), "2025");
		assertNull("The year keeps the folder icon.", year.getIndexPicture());
		assertFalse("The album is not named anywhere: " + response.body(), response.body().contains(ALBUM_TITLE));
		assertFalse(response.body(), response.body().contains("Lake"));
	}

	public void testAShareLinkThatMayNotSeeThePictureLearnsNoName() throws Exception {
		String token = issue("alice", "Years", "Grandma", "", Privacy.PUBLIC, Ratings.MIN);
		FakeResponse response = get("/", "json", token);
		assertEquals(response.body(), HttpServletResponse.SC_OK, response.status());
		assertNull(entry(listing(response), "2025").getIndexPicture());
		assertFalse("The album is not named anywhere: " + response.body(), response.body().contains("Lake"));
	}

	public void testAShareLinkThatMaySeeThePictureIsToldTheAlbum() throws Exception {
		String token = issue("alice", "Years", "Grandma", "", Privacy.MEMBERS, Ratings.MIN);
		FakeResponse response = get("/", "json", token);
		assertEquals(response.body(), HttpServletResponse.SC_OK, response.status());
		assertEquals(ALBUM_TITLE, entry(listing(response), "2025").getIndexPicture().getAlbum());
	}

	private FolderInfo year(String path, String token) throws Exception {
		FakeResponse response = get(path, "json", token);
		assertEquals(response.body(), HttpServletResponse.SC_OK, response.status());
		return entry(listing(response), "2025");
	}
}
