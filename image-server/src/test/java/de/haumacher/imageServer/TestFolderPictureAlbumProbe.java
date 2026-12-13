/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.shared.model.FolderMatch;
import de.haumacher.imageServer.shared.model.FolderMatches;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.HashMap;
import java.util.Map;

/**
 * Probe of issues #338 and #332 together: a folder of folders found by the search's folder search
 * with its picture names the album the picture comes from to whoever is shown the picture, and to
 * nobody else.
 */
@SuppressWarnings("javadoc")
public class TestFolderPictureAlbumProbe extends ShareTestCase {

	@Override
	protected void setUp() throws Exception {
		super.setUp();
		SharingFixture.album(_base, "Years/2025/2025-06-01 Lake", "Lakeside",
			"[\"ImagePart\",{\"name\":\"public.jpg\",\"width\":4,\"height\":3}],"
				+ "[\"ImagePart\",{\"name\":\"members.jpg\",\"width\":4,\"height\":3,\"privacy\":1}]",
			"public.jpg", "members.jpg");
		Path album = _base.resolve("Years/2025/2025-06-01 Lake/index.json");
		String sidecar = new String(Files.readAllBytes(album), StandardCharsets.UTF_8);
		Files.write(album, sidecar.replace("\"parts\":", "\"indexPicture\":{\"image\":\"members.jpg\",\"scale\":1.0},"
			+ "\"parts\":").getBytes(StandardCharsets.UTF_8));
		Files.write(_base.resolve("Years/2025/index.json"),
			"[\"ListingInfo\",{\"title\":\"Jahrgang\",\"index\":\"2025-06-01 Lake\"}]".getBytes(StandardCharsets.UTF_8));
		Files.write(_base.resolve("Years/index.json"),
			"[\"ListingInfo\",{\"title\":\"Years\"}]".getBytes(StandardCharsets.UTF_8));
		restartServer();
	}

	public void testTheFolderFoundWithItsPictureNamesTheAlbumToWhoeverSeesIt() throws Exception {
		FolderMatch year = found(SharingFixture.DAVE, true);
		assertNotNull(year.getFolder().getIndexPicture());
		assertEquals("Lakeside", year.getFolder().getIndexPicture().getAlbum());
	}

	public void testWithoutPicturesNothingIsNamed() throws Exception {
		FolderMatch year = found(SharingFixture.DAVE, false);
		assertNull(year.getFolder().getIndexPicture());
	}

	public void testWhoeverMayNotSeeThePictureIsNotToldItsAlbumByTheFolderFound() throws Exception {
		FolderMatch year = found(SharingFixture.EVE, true);
		assertNull("The folder found keeps its icon.", year.getFolder().getIndexPicture());
	}

	/** The match of the folder titled "Jahrgang" for the given caller. */
	private FolderMatch found(String token, boolean pictures) throws Exception {
		Map<String, String> parameters = new HashMap<>();
		parameters.put("type", ImageServlet.FOLDERS_TYPE);
		parameters.put(ImageServlet.FOLDERS_TEXT_PARAMETER, "Jahrgang");
		if (pictures) {
			parameters.put(ImageServlet.FOLDERS_PICTURES_PARAMETER, "true");
		}
		FolderMatches matches =
			FolderMatches.readFolderMatches(reader(body(getWithParameters("/", token, parameters))));
		for (FolderMatch match : matches.getFolders()) {
			if (match.getPath().equals("Years/2025")) {
				return match;
			}
		}
		throw new AssertionError("The folder was not found: " + matches);
	}
}
