package de.haumacher.imageServer;

import static de.haumacher.imageServer.TestSavedSearch.and;
import static de.haumacher.imageServer.TestSavedSearch.person;
import static de.haumacher.imageServer.TestSavedSearch.write;

import de.haumacher.imageServer.TestImageServletPut.FakeResponse;
import de.haumacher.imageServer.faces.FaceDetection;
import de.haumacher.imageServer.shared.model.AlbumInfo;
import de.haumacher.imageServer.shared.model.AlbumPart;
import de.haumacher.imageServer.shared.model.ImagePart;
import de.haumacher.imageServer.shared.model.Person;
import de.haumacher.imageServer.shared.model.Resource;
import de.haumacher.imageServer.shared.model.SearchQuery;
import java.util.ArrayList;
import java.util.List;

@SuppressWarnings("javadoc")
public class TestMergeSearchRepro extends FacesTestCase {
	@Override
	protected void setUp() throws Exception {
		super.setUp();
		FaceDetection.setDetector(preview -> new FaceDetection.Result(800, 600,
			List.of(new FaceDetection.Detected(300, 200, 200, 200, 0.99, new float[128]))));
	}

	public void testConfirmedIsFoundAfterAMerge() throws Exception {
		createSpace(A_ONE, B);
		index();
		Person anna = created("Anna");
		Person bob = created("Bob");
		FakeResponse tagged = post("/" + ALBUM + "/", "tag-faces", "{\"faces\":[{\"image\":\"" + A_ONE
			+ "\",\"face\":0,\"person\":\"" + anna.getId() + "\",\"state\":\"CONFIRMED\"}]}", _adminToken);
		assertEquals(tagged.body(), 200, tagged.status());
		assertEquals(List.of(ALBUM + "/" + A_ONE), search(and(person(anna.getId()))));
		FakeResponse merged = post("/", "merge-persons",
			"{\"into\":\"" + bob.getId() + "\",\"from\":\"" + anna.getId() + "\"}", _adminToken);
		assertEquals(merged.body(), 200, merged.status());
		assertEquals("survivor", List.of(ALBUM + "/" + A_ONE), search(and(person(bob.getId()))));
		assertEquals("merged away", List.of(ALBUM + "/" + A_ONE), search(and(person(anna.getId()))));
	}

	private List<String> search(SearchQuery query) throws Exception {
		FakeResponse response = post("/", ImageServlet.SEARCH_ACTION, write(query), _adminToken);
		assertEquals(response.body(), 200, response.status());
		List<String> result = new ArrayList<>();
		for (AlbumPart part : ((AlbumInfo) Resource.readResource(reader(response.body()))).getParts()) {
			if (part instanceof ImagePart) {
				result.add(((ImagePart) part).getName());
			}
		}
		return result;
	}

	private Person created(String name) throws Exception {
		FakeResponse response = post("/", "create-person", "{\"name\":\"" + name + "\"}", _adminToken);
		assertEquals(response.body(), 200, response.status());
		return Person.readPerson(reader(response.body()));
	}
}
