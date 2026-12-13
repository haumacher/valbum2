/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.index.SpaceIndex;
import de.haumacher.imageServer.shared.model.SearchMedia;
import de.haumacher.imageServer.shared.model.SearchNot;
import de.haumacher.imageServer.shared.model.SearchOr;
import de.haumacher.imageServer.shared.model.SearchQuery;
import de.haumacher.imageServer.shared.model.SearchText;
import jakarta.servlet.http.HttpServletResponse;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;

/**
 * Test case for issue #332: a text that stands alone in a query finds a photograph only where one
 * of its words at least is the photograph's own (its description, a label, a place name); the
 * title and subtitle of its album count for the other words. Beside another criterion the text
 * narrows as before, and an excluded text excludes by the album's title too.
 *
 * <p>
 * The library of {@link TestSavedSearch} with two more albums:
 * </p>
 *
 * <pre>
 * Rom               "Rom"
 *   kolosseum.jpg   2020-01-01  Anne  "Kolosseum"
 *   labelled.jpg    2020-01-02  Anne  label Rom
 *   bare.jpg        2020-01-03  Anne
 *   hunde.jpg       2020-01-04        "Die Hunde"
 *   lakes.jpg       2020-01-05        "Children running along the lakes"
 * Ferien            "Ferien"
 *   place.jpg       2020-02-01        place Rom
 * </pre>
 */
@SuppressWarnings("javadoc")
public class TestTextStandingAlone extends TestSavedSearch {

	/** This class's own tests alone. */
	public static junit.framework.Test suite() {
		return TestUnreadableSidecarViews.own(TestTextStandingAlone.class);
	}

	private static final String KOLOSSEUM = "Rom/kolosseum.jpg";

	private static final String LABELLED = "Rom/labelled.jpg";

	private static final String BARE = "Rom/bare.jpg";

	private static final String HUNDE = "Rom/hunde.jpg";

	private static final String LAKES = "Rom/lakes.jpg";

	private static final String PLACE = "Ferien/place.jpg";

	@Override
	protected void setUp() throws Exception {
		super.setUp();
		SharingFixture.album(_base, "Rom", "Rom",
			part("kolosseum.jpg", day(2020, 1, 1), ",\"comment\":\"Kolosseum\"", _anne) + ","
				+ part("labelled.jpg", day(2020, 1, 2), ",\"labels\":[{\"name\":\"Rom\"}]", _anne) + ","
				+ part("bare.jpg", day(2020, 1, 3), "", _anne) + ","
				+ part("hunde.jpg", day(2020, 1, 4), ",\"comment\":\"Die Hunde\"", (String[]) null) + ","
				+ part("lakes.jpg", day(2020, 1, 5), ",\"comment\":\"Children running along the lakes\"",
					(String[]) null),
			"kolosseum.jpg", "labelled.jpg", "bare.jpg", "hunde.jpg", "lakes.jpg");
		SharingFixture.album(_base, "Ferien", "Ferien",
			part("place.jpg", day(2020, 2, 1),
				",\"places\":{\"tags\":[{\"geonameId\":3169070,\"name\":\"Rom\",\"kind\":\"PLACE\"}]}", (String[]) null),
			"place.jpg");
		restartServer();
	}

	@Override
	protected void tearDown() throws Exception {
		SearchIndex._writeAsBefore332 = false;
		super.tearDown();
	}

	// --- The issue's table. ---

	public void testATextAloneMustMatchThePhotoItself() throws Exception {
		assertEquals("The label and the place, not the bare photo nor the one about something else.",
			Arrays.asList(LABELLED, PLACE), search("/", and(text("Rom"))));
		assertEquals("The root a text itself.", Arrays.asList(LABELLED, PLACE), search("/", root(text("Rom"))));
	}

	public void testTheAlbumTitleCountsForTheOtherWords() throws Exception {
		assertEquals(Arrays.asList(KOLOSSEUM), search("/", and(text("Rom Kolosseum"))));
		assertEquals("Texts beside texts stand alone, too: one word of all of them the photo's own.",
			Arrays.asList(KOLOSSEUM), search("/", and(text("Rom"), text("Kolosseum"))));
	}

	public void testBesideAnotherCriterionTheTextNarrowsAsBefore() throws Exception {
		assertEquals("Every photo of the person in the album, the bare one included.",
			Arrays.asList(KOLOSSEUM, LABELLED, BARE), search("/", and(person(_anne), text("Rom"))));
		assertEquals(Arrays.asList(HUNDE, LAKES, PLACE), search("/", and(text("Rom"), SearchMedia.create().setVideo(false),
			SearchNot.create().setCriterion(person(_anne)))));
	}

	public void testAnExcludedTextExcludesByTheAlbumTitle() throws Exception {
		List<String> found = search("/", and(SearchNot.create().setCriterion(text("Rom"))));
		for (String name : Arrays.asList(KOLOSSEUM, LABELLED, BARE, HUNDE, LAKES, PLACE)) {
			assertFalse(name, found.contains(name));
		}
		assertTrue("The rest of the library.", found.contains("Family/2024 Garden/both.jpg"));
	}

	public void testATextBesideAnExcludedTextDoesNotStandAlone() throws Exception {
		// The root is an "all" with a "not" in it: not every member is a text, so the album's title
		// is enough, as beside every other criterion.
		assertEquals(Arrays.asList(LABELLED, BARE, HUNDE, LAKES, PLACE),
			search("/", and(text("Rom"), SearchNot.create().setCriterion(text("Kolosseum")))));
	}

	public void testATextInsideAnAnyDoesNotStandAlone() throws Exception {
		SearchOr any = SearchOr.create().setCriteria(new ArrayList<>(Arrays.asList(text("Rom"))));
		assertEquals(Arrays.asList(KOLOSSEUM, LABELLED, BARE, HUNDE, LAKES), search("/Rom/", and(any)).stream()
			.map(name -> "Rom/" + name).toList());
	}

	public void testStemsAndPrefixesOnThePhotosOwnWords() throws Exception {
		assertEquals("A German inflection.", Arrays.asList(HUNDE), search("/", and(text("Hunden"))));
		assertEquals("An English inflection.", Arrays.asList(LAKES), search("/", and(text("runs"))));
		assertEquals("A word begun.", Arrays.asList(KOLOSSEUM), search("/", and(text("Kolos"))));
		assertEquals("The album's title beside a stem.", Arrays.asList(HUNDE), search("/", and(text("Rom Hunden"))));
		assertEquals("The album's title begun beside an English stem.", Arrays.asList(LAKES),
			search("/", and(text("Ro runs"))));
		assertEquals("A word begun matches no word of the album alone.", Collections.emptyList(),
			search("/", and(text("Fer"))));
	}

	// --- Saved searches. ---

	public void testASavedSearchFollowsTheRule() throws Exception {
		createSearch("/R", and(text("Rom")));
		assertEquals(Arrays.asList(LABELLED, PLACE), names(album(get("/R/", "json", SharingFixture.ALICE))));
		assertEquals(HttpServletResponse.SC_OK, get("/R/" + LABELLED, "tn", SharingFixture.ALICE).status());
		assertEquals("A photo the saved search does not find is not there.", HttpServletResponse.SC_NOT_FOUND,
			get("/R/" + BARE, "tn", SharingFixture.ALICE).status());
	}

	// --- An index of the build before. ---

	public void testAnIndexOfTheBuildBeforeIsUpgradedInTheBackground() throws Exception {
		// The build before: the whole text alone, no own words, and no record of it.
		servlet().destroy();
		TestPlaceTags.delete(SpaceIndex.directoryOf(_base));
		SearchIndex._writeAsBefore332 = true;
		restartServer();
		servlet().searchIndex().build();
		assertEquals(Arrays.asList(KOLOSSEUM, LABELLED, BARE), search("/", and(person(_anne), text("Rom"))));
		servlet().destroy();
		SearchIndex._writeAsBefore332 = false;
		restartServer();

		SearchIndex index = servlet().searchIndex();
		index.setSyncOnRequest(Boolean.FALSE);
		assertEquals("Before the background read it again: nothing found by its own words, no failure.",
			Collections.emptyList(), search("/", and(text("Rom"))));
		assertEquals("A text beside another criterion answers at once.", Arrays.asList(KOLOSSEUM, LABELLED, BARE),
			search("/", and(person(_anne), text("Rom"))));
		assertEquals(0, index.reads());

		// What the background does: every folder it visits is read again, its stamps reset.
		index.build();
		assertTrue("Every album was read again.", index.reads() >= 4);
		assertEquals(Arrays.asList(LABELLED, PLACE), search("/", and(text("Rom"))));
		assertEquals(Arrays.asList(KOLOSSEUM), search("/", and(text("Rom Kolosseum"))));

		servlet().destroy();
		restartServer();
		SearchIndex reopened = servlet().searchIndex();
		reopened.setSyncOnRequest(null);
		assertEquals(Arrays.asList(LABELLED, PLACE), search("/", and(text("Rom"))));
		assertEquals("Upgraded once: nothing is read again at the next start.", 0, reopened.reads());
	}

	// --- Probe of the review: the photo's own words follow what is saved. ---

	public void testProbeWordsSavedLaterCountAndWordsRemovedNoLonger() throws Exception {
		assertEquals(Arrays.asList(LABELLED, PLACE), search("/", and(text("Rom"))));

		String album = body(get("/Rom/", "json", SharingFixture.ALICE));
		String described = album.replaceFirst("(\"name\":\"bare.jpg\".*?\"comment\":)\"\"", "$1\"Rom bei Nacht\"");
		assertFalse("The fixture is as the probe expects it.", described.equals(album));
		String unlabelled = described.replace("\"labels\":[{\"name\":\"Rom\"}]", "\"labels\":[]");
		assertFalse(unlabelled.equals(described));
		assertEquals(HttpServletResponse.SC_OK, put("/Rom/", unlabelled, SharingFixture.ALICE).status());

		assertEquals("The description saved counts at once, the label removed no longer.", Arrays.asList(BARE, PLACE),
			search("/", and(text("Rom"))));
		assertEquals("Beside a person the album's title still finds all of hers.",
			Arrays.asList(KOLOSSEUM, LABELLED, BARE), search("/", and(person(_anne), text("Rom"))));
	}

	// --- Helpers. ---

	private static SearchText text(String text) {
		return SearchText.create().setText(text);
	}

	private static SearchQuery root(SearchText text) {
		return SearchQuery.create().setVersion(1).setRoot(text);
	}
}
