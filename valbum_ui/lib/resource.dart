import 'package:jsontool/jsontool.dart';

/// Common functionality for JSON generation and parsing.
abstract class _JsonObject {
	@override
	String toString() {
		var buffer = StringBuffer();
		writeTo(jsonStringWriter(buffer));
		return buffer.toString();
	}

	/// The ID to announce the type of the object.
	String _jsonType();

	/// Reads the object contents (after the type information).
	void _readContent(JsonReader json) {
		json.expectObject();
		while (json.hasNextKey()) {
			var key = json.nextKey();
			_readProperty(key!, json);
		}
	}

	/// Reads the value of the property with the given name.
	void _readProperty(String key, JsonReader json) {
		json.skipAnyValue();
	}

	/// Writes this object to the given writer (including type information).
	void writeTo(JsonSink json) {
		json.startArray();
		json.addString(_jsonType());
		writeContent(json);
		json.endArray();
	}

	/// Writes the contents of this object to the given writer (excluding type information).
	void writeContent(JsonSink json) {
		json.startObject();
		_writeProperties(json);
		json.endObject();
	}

	/// Writes all key/value pairs of this object.
	void _writeProperties(JsonSink json) {
		// No properties.
	}
}

/// Visitor interface for Resource.
abstract class ResourceVisitor<R, A> implements FolderResourceVisitor<R, A>, AlbumPartVisitor<R, A> {
	R visitErrorInfo(ErrorInfo self, A arg);
}

///  Base class for a resource being displayed as view in a photo album.
abstract class Resource extends _JsonObject {
	/// Creates a Resource.
	Resource();

	/// Parses a Resource from a string source.
	static Resource? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a Resource instance from the given reader.
	static Resource? read(JsonReader json) {
		Resource? result;

		json.expectArray();
		if (!json.hasNext()) {
			return null;
		}

		switch (json.expectString()) {
			case "ErrorInfo": result = ErrorInfo(); break;
			case "AlbumInfo": result = AlbumInfo(); break;
			case "ListingInfo": result = ListingInfo(); break;
			case "Heading": result = Heading(); break;
			case "ImageGroup": result = ImageGroup(); break;
			case "ImagePart": result = ImagePart(); break;
			default: result = null;
		}

		if (!json.hasNext() || json.tryNull()) {
			return null;
		}

		if (result == null) {
			json.skipAnyValue();
		} else {
			result._readContent(json);
		}
		json.endArray();

		return result;
	}

	R visitResource<R, A>(ResourceVisitor<R, A> v, A arg);

}

/// Visitor interface for FolderResource.
abstract class FolderResourceVisitor<R, A> {
	R visitAlbumInfo(AlbumInfo self, A arg);
	R visitListingInfo(ListingInfo self, A arg);
}

///  {@link Resource} representing a directory.
abstract class FolderResource extends Resource {
	///  The path where the {@link Resource} is located on the server relative to it's base directory
	String path;

	///  What the caller may do with this folder, see issue #49.
	/// 
	///  <p>
	///  The {@link RightName#name names} of the rights the caller holds here: <code>view</code>,
	///  <code>download</code>, <code>contribute</code>, <code>edit</code>. The stronger rights imply
	///  the weaker ones, so an editor is answered with all four and a reader with
	///  <code>view</code> alone. It travels with every folder answer, so that the app can show what
	///  the caller may do without asking a second time.
	///  </p>
	/// 
	///  <p>
	///  Derived by the server on every read from the grants on this folder and its ancestors, exactly
	///  like {@link AlbumInfo#effectiveDate}, and never stored: the server clears this field before a
	///  sidecar is written, so that a round trip through a client cannot freeze somebody's rights into
	///  <code>index.json</code>. A sidecar that carries it nevertheless is read without complaint and
	///  answered with the derived value.
	///  </p>
	/// 
	///  <p>
	///  A list of messages, not a list of plain strings: the Dart backend of the model generator
	///  mis-types a <code>repeated string</code> field, see {@link UploadCheck#hashes}.
	///  </p>
	List<RightName> rights;

	/// Creates a FolderResource.
	FolderResource({
			this.path = "", 
			this.rights = const [], 
	});

	/// Parses a FolderResource from a string source.
	static FolderResource? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a FolderResource instance from the given reader.
	static FolderResource? read(JsonReader json) {
		FolderResource? result;

		json.expectArray();
		if (!json.hasNext()) {
			return null;
		}

		switch (json.expectString()) {
			case "AlbumInfo": result = AlbumInfo(); break;
			case "ListingInfo": result = ListingInfo(); break;
			default: result = null;
		}

		if (!json.hasNext() || json.tryNull()) {
			return null;
		}

		if (result == null) {
			json.skipAnyValue();
		} else {
			result._readContent(json);
		}
		json.endArray();

		return result;
	}

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "rights": {
				json.expectArray();
				rights = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = RightName.read(json);
						if (value != null) {
							rights.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("rights");
		json.startArray();
		for (var _element in rights) {
			_element.writeContent(json);
		}
		json.endArray();
	}

	R visitFolderResource<R, A>(FolderResourceVisitor<R, A> v, A arg);

	@override
	R visitResource<R, A>(ResourceVisitor<R, A> v, A arg) => visitFolderResource(v, arg);

}

///  One label of a photograph, see {@link ImagePart#labels} and issue #213.
class LabelName extends _JsonObject {
	///  The label as the author typed it, compared exactly.
	String name;

	/// Creates a LabelName.
	LabelName({
			this.name = "", 
	});

	/// Parses a LabelName from a string source.
	static LabelName? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a LabelName instance from the given reader.
	static LabelName read(JsonReader json) {
		LabelName result = LabelName();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "LabelName";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "name": {
				name = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("name");
		json.addString(name);
	}

}

///  The name of a single right, see {@link FolderResource#rights}.
class RightName extends _JsonObject {
	///  One of <code>view</code>, <code>download</code>, <code>contribute</code>, <code>edit</code>.
	String name;

	/// Creates a RightName.
	RightName({
			this.name = "", 
	});

	/// Parses a RightName from a string source.
	static RightName? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a RightName instance from the given reader.
	static RightName read(JsonReader json) {
		RightName result = RightName();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "RightName";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "name": {
				name = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("name");
		json.addString(name);
	}

}

///  What an {@link AlbumInfo} is: an ordinary album, or the inbox of its space, see issues #131 and
///  #226.
/// 
///  <p>
///  An inbox is a <em>kind of album</em> and not a resource of its own: the same folder, the same
///  <code>index.json</code>, the same parts, so that every mechanism an album has — upload, hashes,
///  moving, deleting, thumbnails, attribution — works there unchanged. Since issue #226 a space has
///  exactly one inbox, the folder its <code>space.json</code> names (<code>inbox</code>, default
///  <code>Inbox</code>), and the kind is <em>derived</em> from that place on every read: the folder
///  is answered {@link #INBOX}, every other album {@link #ALBUM}, whatever an older sidecar says.
///  It is never stored any more — a sidecar written before #226 that says <code>INBOX</code> is read
///  as an album unless it is the space's inbox, and loses the word on its next ordinary write.
///  </p>
enum AlbumKind {
	///  An ordinary album: the author's order, the author's groups, the author's headings.
	album,
	///  An inbox: photographs waiting to be sorted into albums.
	/// 
	///  <p>
	///  The server answers an inbox {@link AlbumInfo#parts flat and by date} whatever the sidecar
	///  lists, gives it no {@link AlbumInfo#effectiveDate date} of its own, files it nowhere, and
	///  never shows it to anybody but a caller who may {@link RightName edit} it — a contributor
	///  sees their own contributions there and nobody else sees that it exists at all. It cannot be
	///  shared by a link.
	///  </p>
	inbox,
	///  A collection, see issues #221 and #307: an album that holds <em>references</em> to photographs
	///  lying in other albums of the space and no file of its own ("best of 2026").
	/// 
	///  <p>
	///  Since issue #307 every album may hold references beside its own files (see
		///  {@link ImagePart#ref}), and a collection is simply an album without files of its own: it is
	///  shown, shared, downloaded and written exactly as any album, and a file uploaded or moved into
	///  it makes it an ordinary album. The kind is <b>stored</b> in <code>index.json</code> for the
	///  builds before issue #307, which know references in a collection only: the server writes it
	///  while the album holds no file of its own and was a collection or holds a reference, and
	///  {@link #ALBUM} otherwise &mdash; never what a client says. It is answered as stored, and the
	///  app shows it as an album. A build before issue #307 reads a collection unchanged; an album
	///  holding files <em>and</em> references it reads without the references, and its next write of
	///  that album drops them (the sidecar it replaces stays beside it as the timestamped backup every
	///  write leaves).
	///  </p>
	/// 
	///  <p>
	///  Order, headings, the album picture, the labels and a description of a reference are the
	///  album's own; everything else a photograph says &mdash; its turn, crop, rating, privacy, time
	///  and faces &mdash; is the photograph's own, answered from and written to the album it lies in.
	///  Nothing is ever copied on disk.
	///  </p>
	collection,
	///  A saved search, see issue #227: an album that holds nothing but a {@link AlbumInfo#query}
	///  and shows, whenever it is opened, the photographs of the space that match it.
	/// 
	///  <p>
	///  Like {@link #COLLECTION} this kind is <b>stored</b> in <code>index.json</code>, written once
	///  when the saved search is created and never changed afterwards. Its sidecar holds the query,
	///  the title, the date, the star and the chosen album picture &mdash; never a part and never a
	///  reference: the parts are answered live, each photograph as its own album shows it to the
	///  caller, named by its path below the folder the search looks in (the folder the saved search
	///  lies in, the root of the space for one at the root). Everything a photograph says &mdash; its
	///  turn, crop, description, rating, privacy, labels &mdash; is the photograph's own, answered
	///  from and written to the album it lies in.
	///  </p>
	search,
}

/// Writes a value of AlbumKind to a JSON stream.
void writeAlbumKind(JsonSink json, AlbumKind value) {
	switch (value) {
		case AlbumKind.album: json.addString("ALBUM"); break;
		case AlbumKind.inbox: json.addString("INBOX"); break;
		case AlbumKind.collection: json.addString("COLLECTION"); break;
		case AlbumKind.search: json.addString("SEARCH"); break;
		default: throw ("No such literal: " + value.name);
	}
}

/// Reads a value of AlbumKind from a JSON stream.
AlbumKind readAlbumKind(JsonReader json) {
	switch (json.expectString()) {
		case "ALBUM": return AlbumKind.album;
		case "INBOX": return AlbumKind.inbox;
		case "COLLECTION": return AlbumKind.collection;
		case "SEARCH": return AlbumKind.search;
		default: return AlbumKind.album;
	}
}

///  Whether a photograph without a description shows the place it was taken in as its caption, see
///  {@link AlbumInfo#placeCaption} and {@link ImagePart#placeCaption}.
/// 
///  <p>
///  The caption of a photograph is its {@link ImagePart#comment description} where it has one;
///  where it has none and its place is shown, the names of its {@link ImagePart#places places}
///  stand there instead, with a link to the map. The album says it for all its photographs, a
///  photograph may say otherwise for itself.
///  </p>
enum PlaceCaption {
	///  Nothing said: a photograph follows its album, and an album shows the places.
	/// 
	///  <p>
	///  The first constant and therefore what a sidecar written before the field reads as. Not
	///  named <code>DEFAULT</code>: that is a reserved word of Dart, which the app's model is
	///  generated in.
	///  </p>
	unset,
	///  The place is shown where there is no description.
	shown,
	///  The place is never shown as caption.
	hidden,
}

/// Writes a value of PlaceCaption to a JSON stream.
void writePlaceCaption(JsonSink json, PlaceCaption value) {
	switch (value) {
		case PlaceCaption.unset: json.addString("UNSET"); break;
		case PlaceCaption.shown: json.addString("SHOWN"); break;
		case PlaceCaption.hidden: json.addString("HIDDEN"); break;
		default: throw ("No such literal: " + value.name);
	}
}

/// Reads a value of PlaceCaption from a JSON stream.
PlaceCaption readPlaceCaption(JsonReader json) {
	switch (json.expectString()) {
		case "UNSET": return PlaceCaption.unset;
		case "SHOWN": return PlaceCaption.shown;
		case "HIDDEN": return PlaceCaption.hidden;
		default: return PlaceCaption.unset;
	}
}

///  {@link Resource} describing a collection of {@link AlbumPart}s.
class AlbumInfo extends FolderResource {
	///  Whether this is an ordinary album or the inbox of its space, see issues #131 and #226, a
	///  collection (issues #221 and #307) or a saved search (issue #227).
	/// 
	///  <p>
	///  The inbox is derived on every read from where the folder lies — the one folder the space's
	///  <code>space.json</code> names is the inbox, nothing else is — and never stored. A collection
	///  is what the album holds, see {@link AlbumKind#COLLECTION}; a saved search is stated once, when
	///  it is created. What a client sends here is ignored.
	///  </p>
	AlbumKind kind;

	///  The title of this album.
	String title;

	///  The subtitle of this album.
	String subTitle;

	///  The date this album is filed under, in milliseconds since the epoch, <code>0</code> when the
	///  author has set none.
	/// 
	///  <p>
	///  The explicit date and only the explicit one: this is what <code>index.json</code> stores and
	///  what the album's properties edit. What the album is actually sorted and placed by is
	///  {@link #effectiveDate}, see issue #48.
	///  </p>
	int date;

	///  The date this album is sorted and placed by, in milliseconds since the epoch, <code>0</code>
	///  when nothing says when it happened.
	/// 
	///  <p>
	///  Derived by the server on every read: the explicit {@link #date}, else the leading date of the
	///  album's folder name (<code>YYYY-MM-DD</code>, <code>YYYY-MM</code> or <code>YYYY</code>),
	///  else the earliest {@link ImagePart#date} of the images the album holds.
	///  </p>
	/// 
	///  <p>
	///  Derived data is never stored: the server clears this field before a sidecar is written, so
	///  that a round trip through a client cannot freeze a derived date into <code>index.json</code>.
	///  A sidecar that carries one nevertheless is read without complaint and answered with the
	///  derived value.
	///  </p>
	int effectiveDate;

	///  Whether the server is still looking for faces in this album, see issue #124.
	/// 
	///  <p>
	///  <code>true</code> while the space has the face index switched on
	///  (<code>space.json</code> <code>faces: on</code>) and not every photograph of this album is
	///  indexed yet, so that the application can say &quot;still looking&quot; and come back, exactly
	///  as it comes back for a video rendition that is not ready (issue #74). The
	///  {@link ImagePart#faces} that are already known are answered meanwhile.
	///  </p>
	/// 
	///  <p>
	///  On the album and not on a listing entry, because the album is what the face editor of issue
	///  #126 stands in: a listing shows folders, and a folder tile has nothing to do with a face.
	///  Derived on every read and never stored, exactly like {@link #effectiveDate}, and answered
	///  only to a caller that is answered faces at all.
	///  </p>
	bool facesPending;

	///  Whether the background work of the space has not recorded this folder yet, see issue #253.
	/// 
	///  <p>
	///  A request never lists a folder nor opens a photograph: it answers what the background
	///  recorded of the folder (its analysis record beside the previews) and what the album's own
	///  <code>index.json</code> says. A folder the background has not reached yet is answered with
	///  the parts its <code>index.json</code> lists (an album an older build wrote), or empty, and
	///  this flag: the app says that the album is being prepared and asks again a moment later.
	///  </p>
	/// 
	///  <p>
	///  Derived on every read and never stored, exactly like {@link #effectiveDate}.
	///  </p>
	bool preparing;

	///  Description of the image used to display this whole album in a listing.
	ThumbnailInfo? indexPicture;

	///  Whether this album stands out in the folder it lies in, see issue #239.
	/// 
	///  <p>
	///  A statement of whoever may edit the album, stored in its own <code>index.json</code> and
	///  written by the ordinary sidecar <code>PUT</code>, like its {@link #title}. The listing above
	///  answers it on the album's tile ({@link FolderInfo#starred}), which the app draws four times
	///  the size of an ordinary one. A sidecar written before the field reads as not starred. An
	///  album and a collection carry it alike; an inbox is never a tile of a listing, so a star on it
	///  is shown nowhere.
	///  </p>
	bool starred;

	///  What a saved search ({@link AlbumKind#SEARCH}, issue #227) looks for; <code>null</code> for
	///  every other kind of album.
	/// 
	///  <p>
	///  <b>Stored</b> in the saved search's <code>index.json</code>, and the one thing it stores
	///  besides its title, date, star and picture. Answered to whoever may see the saved search, so
	///  that an editor can change it ("Edit search") with an ordinary sidecar <code>PUT</code>.
	///  </p>
	SearchQuery? query;

	///  Why a saved search (or the answer of <code>?action=search</code>) holding a
	///  {@link SearchSimilar} criterion found nothing, see issue #257: the photograph it compares with
	///  is not there for the caller, or has not been described yet. {@link SearchProblem#NONE} for
	///  every other answer.
	/// 
	///  <p>
	///  Such an answer holds no photograph and is no error: the saved search opens with its title and
	///  says why, in the app's words. Derived on every read and <b>never stored</b>.
	///  </p>
	SearchProblem searchProblem;

	///  The bursts of this album, see issue #257: photographs that look alike and were taken within a
	///  few minutes of each other, which the app shows as one tile, the best shot on top.
	/// 
	///  <p>
	///  <b>Derived on every read and never stored</b>, exactly like {@link #effectiveDate}: the
	///  server chains the photographs of each section of the album (the parts between two
		///  {@link Heading}s) in the order they were taken, and two neighbours belong to one stack where
	///  the cosine of their pictures' vectors is at least the burst threshold and they were taken at
	///  most the burst gap apart (the space's {@link SpaceSettings#burst}, else
	///  <code>ContentSearch#BURST_THRESHOLD</code>; <code>ContentSearch#BURST_GAP</code>). Only where the space has the content search on and the
	///  photographs have their vectors; a video, a photograph without a vector or without a date, a
	///  group's member and the trash never join a stack. Built from what the caller is answered: a
	///  stack never names a photograph the caller is not shown, and holds at least two.
	///  </p>
	/// 
	///  <p>
	///  Presentation only: a stack hides nothing from the viewer, the downloads, the counts or the
	///  index picture, and an ordinary or a saved search, a collection and the inbox carry none. A
	///  reference ({@link ImagePart#ref}, issue #307) never joins a stack: a burst is a run of shots
	///  of the album they lie in, which stacks them there. A client that writes the album back has the
	///  field cleared before the sidecar is written.
	///  </p>
	List<PhotoStack> stacks;

	///  Whether the photographs of this album show the place they were taken in as their caption
	///  where they have no description.
	/// 
	///  <p>
	///  {@link PlaceCaption#UNSET} means <b>shown</b>: an album written before the field shows the
	///  places, and an album where they are unwanted says {@link PlaceCaption#HIDDEN} once. A
	///  photograph may say otherwise for itself, see {@link ImagePart#placeCaption}. Stored in the
	///  album's <code>index.json</code> and written by the ordinary sidecar <code>PUT</code>, like
	///  its {@link #title}; a collection and a saved search carry it as their own statement.
	///  </p>
	PlaceCaption placeCaption;

	///  The list of images in this album.
	List<AlbumPart> parts;

	///  All {@link ImagePart}s indexed by their {@link ImagePart#name}.
	Map<String, ImagePart> imageByName;

	///  The minimum {@link ImagePart#rating} of an {@link ImagePart} to be displayed.
	/// 
	///  <p>The value is set by the UI to remember the current display settings of an {@link AlbumInfo} while browsing its contents</p>
	int minRating;

	/// Creates a AlbumInfo.
	AlbumInfo({
			super.path, 
			super.rights, 
			this.kind = AlbumKind.album, 
			this.title = "", 
			this.subTitle = "", 
			this.date = 0, 
			this.effectiveDate = 0, 
			this.facesPending = false, 
			this.preparing = false, 
			this.indexPicture, 
			this.starred = false, 
			this.query, 
			this.searchProblem = SearchProblem.none, 
			this.stacks = const [], 
			this.placeCaption = PlaceCaption.unset, 
			this.parts = const [], 
			this.imageByName = const {}, 
			this.minRating = 0, 
	});

	/// Parses a AlbumInfo from a string source.
	static AlbumInfo? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a AlbumInfo instance from the given reader.
	static AlbumInfo read(JsonReader json) {
		AlbumInfo result = AlbumInfo();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "AlbumInfo";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "kind": {
				kind = readAlbumKind(json);
				break;
			}
			case "title": {
				title = json.expectString();
				break;
			}
			case "subTitle": {
				subTitle = json.expectString();
				break;
			}
			case "date": {
				date = json.expectInt();
				break;
			}
			case "effectiveDate": {
				effectiveDate = json.expectInt();
				break;
			}
			case "facesPending": {
				facesPending = json.expectBool();
				break;
			}
			case "preparing": {
				preparing = json.expectBool();
				break;
			}
			case "indexPicture": {
				indexPicture = json.tryNull() ? null : ThumbnailInfo.read(json);
				break;
			}
			case "starred": {
				starred = json.expectBool();
				break;
			}
			case "query": {
				query = json.tryNull() ? null : SearchQuery.read(json);
				break;
			}
			case "searchProblem": {
				searchProblem = readSearchProblem(json);
				break;
			}
			case "stacks": {
				json.expectArray();
				stacks = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = PhotoStack.read(json);
						if (value != null) {
							stacks.add(value);
						}
					}
				}
				break;
			}
			case "placeCaption": {
				placeCaption = readPlaceCaption(json);
				break;
			}
			case "parts": {
				json.expectArray();
				parts = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = AlbumPart.read(json);
						if (value != null) {
							parts.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("kind");
		writeAlbumKind(json, kind);

		json.addKey("title");
		json.addString(title);

		json.addKey("subTitle");
		json.addString(subTitle);

		json.addKey("date");
		json.addNumber(date);

		json.addKey("effectiveDate");
		json.addNumber(effectiveDate);

		json.addKey("facesPending");
		json.addBool(facesPending);

		json.addKey("preparing");
		json.addBool(preparing);

		var _indexPicture = indexPicture;
		if (_indexPicture != null) {
			json.addKey("indexPicture");
			_indexPicture.writeContent(json);
		}

		json.addKey("starred");
		json.addBool(starred);

		var _query = query;
		if (_query != null) {
			json.addKey("query");
			_query.writeContent(json);
		}

		json.addKey("searchProblem");
		writeSearchProblem(json, searchProblem);

		json.addKey("stacks");
		json.startArray();
		for (var _element in stacks) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("placeCaption");
		writePlaceCaption(json, placeCaption);

		json.addKey("parts");
		json.startArray();
		for (var _element in parts) {
			_element.writeTo(json);
		}
		json.endArray();
	}

	@override
	R visitFolderResource<R, A>(FolderResourceVisitor<R, A> v, A arg) => v.visitAlbumInfo(this, arg);

}

/// Visitor interface for AlbumPart.
abstract class AlbumPartVisitor<R, A> implements AbstractImageVisitor<R, A> {
	R visitHeading(Heading self, A arg);
}

///  Base class for contents of an {@link AlbumInfo}.
abstract class AlbumPart extends Resource {
	///  The {@link AlbumInfo}, this one is part of.
	AlbumInfo? owner;

	/// Creates a AlbumPart.
	AlbumPart({
			this.owner, 
	});

	/// Parses a AlbumPart from a string source.
	static AlbumPart? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a AlbumPart instance from the given reader.
	static AlbumPart? read(JsonReader json) {
		AlbumPart? result;

		json.expectArray();
		if (!json.hasNext()) {
			return null;
		}

		switch (json.expectString()) {
			case "Heading": result = Heading(); break;
			case "ImageGroup": result = ImageGroup(); break;
			case "ImagePart": result = ImagePart(); break;
			default: result = null;
		}

		if (!json.hasNext() || json.tryNull()) {
			return null;
		}

		if (result == null) {
			json.skipAnyValue();
		} else {
			result._readContent(json);
		}
		json.endArray();

		return result;
	}

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);
	}

	R visitAlbumPart<R, A>(AlbumPartVisitor<R, A> v, A arg);

	@override
	R visitResource<R, A>(ResourceVisitor<R, A> v, A arg) => visitAlbumPart(v, arg);

}

///  One burst of an album, see {@link AlbumInfo#stacks}: derived, never stored.
class PhotoStack extends _JsonObject {
	///  The photographs of the stack by their {@link ImagePart#name names}, at least two, the best shot
	///  first: the highest {@link ImagePart#rating} where a member is rated, else the sharpest and best
	///  exposed by the measure the server keeps beside the vectors, else the first taken; the others in
	///  the order they were taken.
	/// 
	///  <p>
	///  A list of messages, not a list of plain strings: the Dart backend of the model generator
	///  mis-types a <code>repeated string</code> field, see {@link UploadCheck#hashes}.
	///  </p>
	List<StackMember> members;

	/// Creates a PhotoStack.
	PhotoStack({
			this.members = const [], 
	});

	/// Parses a PhotoStack from a string source.
	static PhotoStack? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a PhotoStack instance from the given reader.
	static PhotoStack read(JsonReader json) {
		PhotoStack result = PhotoStack();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "PhotoStack";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "members": {
				json.expectArray();
				members = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = StackMember.read(json);
						if (value != null) {
							members.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("members");
		json.startArray();
		for (var _element in members) {
			_element.writeContent(json);
		}
		json.endArray();
	}

}

///  A photograph of a {@link PhotoStack}.
class StackMember extends _JsonObject {
	///  The {@link ImagePart#name} of the photograph in its album.
	String name;

	/// Creates a StackMember.
	StackMember({
			this.name = "", 
	});

	/// Parses a StackMember from a string source.
	static StackMember? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a StackMember instance from the given reader.
	static StackMember read(JsonReader json) {
		StackMember result = StackMember();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "StackMember";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "name": {
				name = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("name");
		json.addString(name);
	}

}

///  A heading row separating images in an album.
class Heading extends AlbumPart {
	///  The text to display.
	String text;

	///  The level of this heading, see issue #158: <code>1</code> a section, <code>2</code> a
	///  subsection below it.
	/// 
	///  <p>
	///  Stored in the album's sidecar like {@link #text}. A sidecar written before the level existed
	///  carries no value, which reads as <code>0</code> and means <code>1</code>, so every older
	///  heading keeps its look; any value other than <code>2</code> is read as a section. In the edit
	///  mode a heading selects the images below it up to the next heading of the same or a higher
	///  level (a smaller number).
	///  </p>
	int level;

	/// Creates a Heading.
	Heading({
			super.owner, 
			this.text = "", 
			this.level = 0, 
	});

	/// Parses a Heading from a string source.
	static Heading? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a Heading instance from the given reader.
	static Heading read(JsonReader json) {
		Heading result = Heading();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "Heading";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "text": {
				text = json.expectString();
				break;
			}
			case "level": {
				level = json.expectInt();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("text");
		json.addString(text);

		json.addKey("level");
		json.addNumber(level);
	}

	@override
	R visitAlbumPart<R, A>(AlbumPartVisitor<R, A> v, A arg) => v.visitHeading(this, arg);

}

/// Visitor interface for AbstractImage.
abstract class AbstractImageVisitor<R, A> {
	R visitImageGroup(ImageGroup self, A arg);
	R visitImagePart(ImagePart self, A arg);
}

///  Part of an album that can be represented as an image.
abstract class AbstractImage extends AlbumPart {
	///  The previous image in the {@link #owner}.
	AbstractImage? previous;

	///  The next image in the {@link #owner}.
	AbstractImage? next;

	///  The first image of the {@link #owner}.
	AbstractImage? home;

	///  The last image of the {@link #owner}.
	AbstractImage? end;

	/// Creates a AbstractImage.
	AbstractImage({
			super.owner, 
			this.previous, 
			this.next, 
			this.home, 
			this.end, 
	});

	/// Parses a AbstractImage from a string source.
	static AbstractImage? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a AbstractImage instance from the given reader.
	static AbstractImage? read(JsonReader json) {
		AbstractImage? result;

		json.expectArray();
		if (!json.hasNext()) {
			return null;
		}

		switch (json.expectString()) {
			case "ImageGroup": result = ImageGroup(); break;
			case "ImagePart": result = ImagePart(); break;
			default: result = null;
		}

		if (!json.hasNext() || json.tryNull()) {
			return null;
		}

		if (result == null) {
			json.skipAnyValue();
		} else {
			result._readContent(json);
		}
		json.endArray();

		return result;
	}

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);
	}

	R visitAbstractImage<R, A>(AbstractImageVisitor<R, A> v, A arg);

	@override
	R visitAlbumPart<R, A>(AlbumPartVisitor<R, A> v, A arg) => visitAbstractImage(v, arg);

}

///  A group of multiple images showing the same content.
class ImageGroup extends AbstractImage {
	///  The index of the {@link ImagePart} in {@link #images} of the image that should be displayed when displaying this {@link ImageGroup} in an album.
	int representative;

	///  List of images that all show the same content. Only the image with  in this album.
	List<ImagePart> images;

	/// Creates a ImageGroup.
	ImageGroup({
			super.previous, 
			super.next, 
			super.home, 
			super.end, 
			super.owner, 
			this.representative = 0, 
			this.images = const [], 
	});

	/// Parses a ImageGroup from a string source.
	static ImageGroup? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a ImageGroup instance from the given reader.
	static ImageGroup read(JsonReader json) {
		ImageGroup result = ImageGroup();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "ImageGroup";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "representative": {
				representative = json.expectInt();
				break;
			}
			case "images": {
				json.expectArray();
				images = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = ImagePart.read(json);
						if (value != null) {
							images.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("representative");
		json.addNumber(representative);

		json.addKey("images");
		json.startArray();
		for (var _element in images) {
			_element.writeContent(json);
		}
		json.endArray();
	}

	@override
	R visitAbstractImage<R, A>(AbstractImageVisitor<R, A> v, A arg) => v.visitImageGroup(this, arg);

}

///  Kind of image.
enum ImageKind {
	///  A JPEG image.
	image,
	///  A mp4 video. 
	/// 
	///  <p>For historical reason, this kind is named "video" and not "mp4".</p>
	video,
	///  A quicktime video.
	quicktime,
}

/// Writes a value of ImageKind to a JSON stream.
void writeImageKind(JsonSink json, ImageKind value) {
	switch (value) {
		case ImageKind.image: json.addString("IMAGE"); break;
		case ImageKind.video: json.addString("VIDEO"); break;
		case ImageKind.quicktime: json.addString("QUICKTIME"); break;
		default: throw ("No such literal: " + value.name);
	}
}

/// Reads a value of ImageKind from a JSON stream.
ImageKind readImageKind(JsonReader json) {
	switch (json.expectString()) {
		case "IMAGE": return ImageKind.image;
		case "VIDEO": return ImageKind.video;
		case "QUICKTIME": return ImageKind.quicktime;
		default: return ImageKind.image;
	}
}

///  Where a photo was taken, see issue #112.
/// 
///  <p>
///  Decimal degrees in WGS 84, positive to the north and to the east, exactly as the EXIF GPS tags
///  of the original say it (<code>GPSLatitude</code>/<code>GPSLongitude</code> with their reference
///  letters, resolved into one signed number each by metadata-extractor).
///  </p>
/// 
///  <p>
///  "No position" is the absent {@link ImagePart#getLocation() location}. A pair of zeroes is no
///  position either (issue #161): a camera with geotagging switched on and no fix yet writes a GPS
///  IFD of zeroes, so <code>0/0</code> says "not filled in" far more often than it says "the Gulf of
///  Guinea". The analysis never answers it, the loader drops it from an older sidecar, and the app
///  shows nothing for it.
///  </p>
class GeoLocation extends _JsonObject {
	///  The latitude in decimal degrees, positive to the north of the equator.
	double latitude;

	///  The longitude in decimal degrees, positive to the east of Greenwich.
	double longitude;

	/// Creates a GeoLocation.
	GeoLocation({
			this.latitude = 0.0, 
			this.longitude = 0.0, 
	});

	/// Parses a GeoLocation from a string source.
	static GeoLocation? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a GeoLocation instance from the given reader.
	static GeoLocation read(JsonReader json) {
		GeoLocation result = GeoLocation();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "GeoLocation";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "latitude": {
				latitude = json.expectDouble();
				break;
			}
			case "longitude": {
				longitude = json.expectDouble();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("latitude");
		json.addNumber(latitude);

		json.addKey("longitude");
		json.addNumber(longitude);
	}

}

///  The region of a photograph that is shown, see issue #212.
/// 
///  <p>
///  Normalised to <code>0..1</code> of the picture <em>as it is shown</em>: the file's own EXIF
///  orientation applied and the {@link ImagePart#getOrientation() orientation} stored beside it
///  applied too &mdash; the upright frame the crop editor draws the picture in, so that
///  {@link #w}&nbsp;&times;&nbsp;{@link #h} of the shown picture is the aspect the album lays the
///  tile out at. The rectangle lies inside the picture (<code>x + w &lt;= 1</code>,
///  <code>y + h &lt;= 1</code>) and has a positive width and height.
///  </p>
/// 
///  <p>
///  Where the same rectangle is spoken of in the frame of the server's rendition (the file upright,
	///  the stored orientation <em>not</em> applied &mdash; the frame of a <code>?type=tn</code> and of
///  every face box), it is named as such, see {@link ThumbnailInfo#getCrop()}.
///  </p>
class Crop extends _JsonObject {
	///  The left edge, as a fraction of the shown picture's width.
	double x;

	///  The top edge, as a fraction of the shown picture's height.
	double y;

	///  The width, as a fraction of the shown picture's width.
	double w;

	///  The height, as a fraction of the shown picture's height.
	double h;

	/// Creates a Crop.
	Crop({
			this.x = 0.0, 
			this.y = 0.0, 
			this.w = 0.0, 
			this.h = 0.0, 
	});

	/// Parses a Crop from a string source.
	static Crop? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a Crop instance from the given reader.
	static Crop read(JsonReader json) {
		Crop result = Crop();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "Crop";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "x": {
				x = json.expectDouble();
				break;
			}
			case "y": {
				y = json.expectDouble();
				break;
			}
			case "w": {
				w = json.expectDouble();
				break;
			}
			case "h": {
				h = json.expectDouble();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("x");
		json.addNumber(x);

		json.addKey("y");
		json.addNumber(y);

		json.addKey("w");
		json.addNumber(w);

		json.addKey("h");
		json.addNumber(h);
	}

}

///  The moment of a video its poster shows, see issue #285 and {@link ImagePart#getPoster()}.
/// 
///  <p>
///  A message rather than a number beside the other fields of the part, so that a video without a
///  chosen moment carries nothing at all in its sidecar, exactly as a sidecar written before this
///  existed.
///  </p>
class VideoPoster extends _JsonObject {
	///  The position in the video in milliseconds from its start: the poster is the frame shown at
	///  this moment (the first one at or after it), never the key frame before it.
	int millis;

	/// Creates a VideoPoster.
	VideoPoster({
			this.millis = 0, 
	});

	/// Parses a VideoPoster from a string source.
	static VideoPoster? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a VideoPoster instance from the given reader.
	static VideoPoster read(JsonReader json) {
		VideoPoster result = VideoPoster();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "VideoPoster";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "millis": {
				millis = json.expectInt();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("millis");
		json.addNumber(millis);
	}

}

///  {@link Resource} describing a single image or video file.
class ImagePart extends AbstractImage {
	///  The kind of this {@link ImagePart}.
	ImageKind kind;

	///  The image (file) name.
	String name;

	///  The last modification date of the image in milliseconds since epoch.
	int date;

	///  The width of the original image in pixels.
	int width;

	///  The height of the original image in pixels.
	int height;

	///  A transformation applied to the image (in addition to the transformation encoded in the image itself).
	Orientation orientation;

	///  A rating of this image from -2 to 2.
	int rating;

	///  A privacy level from 0 to 2.
	int privacy;

	///  A comment describing what this image contains.
	/// 
	///  <p>
	///  For a {@link #ref reference} it is the album's own description of the photograph where the
	///  album has one, and the photograph's own otherwise, see issue #307; a write of the album stores
	///  what is written there as the album's own, and the photograph's own description written back
	///  unchanged as none.
	///  </p>
	String comment;

	///  The camera that took this image, see issue #78.
	/// 
	///  <p>
	///  A short label built from the EXIF <code>Make</code> and <code>Model</code> of the original:
	///  both trimmed, joined with a single blank, and the make left out when the model already
	///  starts with it (<code>Canon</code> and <code>Canon EOS 5D</code> make
	///  <code>Canon EOS 5D</code>, not <code>Canon Canon EOS 5D</code>). Phones say the same way
	///  what they are (<code>SAMSUNG SM-G991B</code>). The empty string when the file says neither,
	///  which is the case for every video whose container carries no make and model.
	///  </p>
	/// 
	///  <p>
	///  A label, not an identifier: it is only ever compared for equality, to select every image of
	///  one camera, and an empty label never matches another empty one.
	///  </p>
	/// 
	///  <p>
	///  Read when the image is analysed and <em>stored</em> in the sidecar, exactly like
	///  {@link #date}: a part a sidecar already lists is never analysed again, so an album written
	///  before this field existed keeps its parts without one until they are analysed afresh.
	///  </p>
	String camera;

	///  Where this image was taken, <code>null</code> when the file says nowhere (issue #112).
	/// 
	///  <p>
	///  Read from the EXIF GPS tags of the original when the image is analysed, and from the
	///  container of a video where that carries a position, and from the XMP
	///  <code>exif:GPSLatitude</code>/<code>exif:GPSLongitude</code> of a file whose GPS IFD says
	///  nothing (issue #161). The absent message is what "the file carries no position" means, and a
	///  pair of zeroes means the same and is never stored, see {@link GeoLocation}.
	///  </p>
	/// 
	///  <p>
	///  <em>Stored</em> in the sidecar, exactly like {@link #getDate() date} and {@link #getCamera()
	///  camera}: a part a sidecar already lists is never analysed again, so an album written before
	///  this field existed keeps its parts without a position until they are analysed afresh, which
	///  <code>?action=reanalyze</code> does on request (issue #161, {@link ReanalyzeResult}). A
	///  round trip read &rarr; write &rarr; read keeps it unchanged, so a client that stores an
	///  album back never loses where its photos were taken.
	///  </p>
	/// 
	///  <p>
	///  It is answered to whoever may see the image and to nobody else: the position follows the
	///  image's own {@link #getPrivacy() privacy level} and nothing besides, so a caller the
	///  {@link #getPrivacy() privacy} filter hands the image to is handed its position with it.
	///  </p>
	GeoLocation? location;

	///  The {@link ImageGroup}, this {@link ImagePart} is part of, or <code>null</code>, if this {@link ImagePart} is not part of a group.
	ImageGroup? group;

	///  Who uploaded this image, see issue #53.
	/// 
	///  <p>
	///  The subject of the caller that stored the file: <code>user:&lt;name&gt;</code>,
	///  <code>token:&lt;id&gt;</code> for a contribution made through a share link, or
	///  <code>anonymous</code> on a server running without authentication. The empty string for a
	///  photo that never came through an upload — one that was in the folder before this build, or
	///  that was copied in with a file manager.
	///  </p>
	/// 
	///  <p>
	///  Recorded once, at the upload, in the hash sidecar beside the photos, and carried along when
	///  the photo is moved to another folder. An upload of contents the folder already holds keeps
	///  the first contributor: whoever brought the photo here is who brought it here.
	///  </p>
	/// 
	///  <p>
	///  Derived by the server on every read, exactly like {@link AlbumInfo#effectiveDate}, and never
	///  stored: the server clears this field before an <code>index.json</code> is written, so that a
	///  round trip through a client can neither freeze an attribution into the album nor lose one.
	///  </p>
	String contributor;

	///  What to show as the contributor of this image, see issue #53 and {@link #contributor}.
	/// 
	///  <p>
	///  The name of the user, or the label of the share link a guest contributed through, as it
	///  stood at the moment of the upload; the empty string when nothing is known. The label is
	///  copied rather than looked up, so a link that was renamed or withdrawn still says who
	///  contributed.
	///  </p>
	/// 
	///  <p>
	///  Derived on every read and never stored, exactly like {@link #contributor}.
	///  </p>
	String contributorLabel;

	///  The faces the server found in this photograph, see issue #124.
	/// 
	///  <p>
	///  Empty for a video (videos are never looked at), for a space whose face index is switched off,
	///  and for every caller that is not a signed-in member: an anonymous visitor of an open space and
	///  a share link are answered no face at all, in the spirit of issue #96.
	///  </p>
	/// 
	///  <p>
	///  Derived on every read from the album's <code>.vacache/faces.json</code> and never stored: the
	///  server clears this field before an <code>index.json</code> is written, exactly like
	///  {@link #contributor}, so a round trip through a client can neither freeze a detection into the
	///  album nor lose one. The embeddings the detection produced never leave the server.
	///  </p>
	List<FaceInfo> faces;

	///  What somebody said about the faces of this photograph, see issue #125.
	/// 
	///  <p>
	///  <b>Stored</b>, and the one piece of the face feature that is: a detection is a guess of a
	///  model and lives in the album's cache, a tag is a human decision and belongs beside the
	///  photograph it is about. Nothing clears this field before an <code>index.json</code> is
	///  written &mdash; unlike {@link #faces}, which is derived on every read.
	///  </p>
	/// 
	///  <p>
	///  The stored statement and the derived answer deliberately do <em>not</em> share a name:
	///  {@link #tags} is what this album says, {@link #faces} is what the server answers, and the
	///  second is built from the first plus the detections of the moment.
	///  </p>
	/// 
	///  <p>
	///  It is written by <code>?action=tag-faces</code> alone, and answered to signed-in members
	///  alone &mdash; exactly like {@link #faces}, see {@link FaceInfo}. A client that reads an album
	///  and writes it back therefore round-trips the tags it was answered; a client too old to know
	///  this field would drop them, which is why the tagging action never goes through a
	///  <code>PUT</code>.
	///  </p>
	List<FaceTag> tags;

	///  The raw file shot beside this photograph, see issue #191: the plain file name of a
	///  <code>.dng</code>, <code>.cr2</code>, <code>.cr3</code>, <code>.nef</code>, <code>.arw</code>,
	///  <code>.orf</code>, <code>.rw2</code> or <code>.raf</code> in the same folder, the empty string
	///  where there is none.
	/// 
	///  <p>
	///  A raw file and the JPEG (or HEIC/HEIF) of the same base name, compared ignoring case, are
	///  <em>the same photograph</em> (the author's decision on #191): one entry of the album, whose
	///  {@link #name} is the JPEG and whose companion is named here. Everything that acts on the photo
	///  acts on both files &mdash; a move, the delete into the trash, the purge, the zip &mdash; while
	///  the hashes, the duplicates and a replacement of #167 take each file on its own. The listing
	///  never shows the companion as a tile of its own; the original of the raw is addressed by its
	///  own name, <code>&lt;album&gt;/&lt;raw&gt;</code>, and answered under the rights, the privacy
	///  and the rating of this photograph.
	///  </p>
	/// 
	///  <p>
	///  <b>Stored</b> in <code>index.json</code>, and absent in a sidecar written before this field
	///  existed, which reads as "none". A part whose companion is gone is answered without one, a
	///  part whose own file is gone and whose companion is still there is answered as the raw (its
	///  edits kept), and a raw whose base name matches a listed JPEG that claims no raw is paired with
	///  it on the next read &mdash; derived on every read and written back by the album's next
	///  ordinary write, reading never writes. A raw without a JPEG of its name is a photograph of its
	///  own, shown through the JPEG preview it carries, and carries no companion.
	///  </p>
	String raw;

	///  The region of this photograph that is shown, <code>null</code> for the whole picture, see
	///  issue #212 and {@link Crop}.
	/// 
	///  <p>
	///  <b>Stored</b> in <code>index.json</code>, and absent in a sidecar written before this field
	///  existed, which reads as "the whole picture". It is a statement about how the photograph is
	///  shown and nothing else: the original is never touched, a download is the whole original, and
	///  the face boxes keep their own frame. The album lays the tile out at the crop's aspect, the
	///  tile asks the server for a rendition of the region (<code>?type=tn&amp;crop=&hellip;</code>)
	///  and the viewer draws the region of the original. Written by <code>?action=crop</code>, and
	///  carried by an ordinary sidecar <code>PUT</code> like every stored field. A video carries none.
	///  </p>
	Crop? crop;

	///  The moment of this video its poster shows, <code>null</code> for the first frame, see issue
	///  #285 and {@link VideoPoster}.
	/// 
	///  <p>
	///  <b>Stored</b> in <code>index.json</code>, and absent in a sidecar written before this field
	///  existed, which reads as "the first frame" &mdash; the poster every video had before. It is a
	///  statement about how the video is shown and nothing else: the original is never touched. The
	///  poster and every tile of the video are the frame at this moment
	///  (<code>?type=tn&amp;poster=&lt;millis&gt;</code>), cached under it, so that another moment is
	///  another picture and never a stale one. Written by <code>?action=poster</code> alone: the
	///  sidecar <code>PUT</code> keeps the stored one whatever it carries, so an app that does not
	///  know the field cannot take it away. A photograph carries none.
	///  </p>
	VideoPoster? poster;

	///  The labels of this photograph, see issue #213: the author's sub-views of the album, "the day
	///  we met Anna and Ben".
	/// 
	///  <p>
	///  <b>Stored</b> in <code>index.json</code>, and absent in a sidecar written before this field
	///  existed, which reads as "none". A photograph may carry several, each once; a label is plain
	///  text compared exactly, and the labels <em>of an album</em> are the labels its photographs
	///  carry &mdash; there is no list of them anywhere else. Set in the edit mode and carried by the
	///  ordinary sidecar <code>PUT</code>; renamed or removed on every photograph of an album at once
	///  by <code>?action=relabel</code> ({@link LabelChange}), which also carries a share link showing
	///  the label along. A share link may show the photographs of one label only
	///  ({@link ShareLink#photoLabel}), and an upload through such a link carries that label.
	///  </p>
	/// 
	///  <p>
	///  Answered to the members of the space only: a share link, an anonymous visitor and the
	///  author's preview as the public sees it are answered no label at all.
	///  </p>
	/// 
	///  <p>
	///  A list of messages, not a list of plain strings: the Dart backend of the model generator
	///  mis-types a <code>repeated string</code> field, see {@link UploadCheck#hashes}.
	///  </p>
	List<LabelName> labels;

	///  The photograph of another album this part of an album stands for, see issues #221 and #307;
	///  <code>null</code> for a file of the album itself.
	/// 
	///  <p>
	///  Any album may hold such <em>references</em> beside its own files (an album holding nothing
		///  else is a {@link AlbumKind#COLLECTION collection}). <b>Stored</b> in the album's
	///  <code>index.json</code>, where a reference holds nothing but its {@link #name} (unique in the
	///  album, among its files too: the source's file name where that is free), this reference, the
	///  album's own {@link #labels}, the album's own {@link #comment description} of it (empty for
	///  none: the photograph's own is shown then) and the photograph's {@link #date} as last seen, a
	///  hint like {@link PhotoRef#path} that places it among the album's photographs by date. A
	///  reference is never a member of an {@link ImageGroup}. Everything else is answered from the
	///  photograph in its own album, as that album shows it to the caller.
	///  </p>
	/// 
	///  <p>
	///  On the wire it is answered to the members of the space with the photograph's <em>current</em>
	///  path, which the app marks the tile with, and left out for a share link, an anonymous visitor
	///  and the public preview, to whom where a photograph lies is nobody's business. A search answer
	///  carries it too, with the path of each match and no hash, see {@link SearchSimilar#ref}.
	///  </p>
	/// 
	///  <p>
	///  A reference is no copy: the search finds the photograph once, where it lies; the duplicates,
	///  the faces, the places, the news and the bursts ({@link AlbumInfo#stacks}) know it there.
	///  </p>
	PhotoRef? ref;

	///  Whether the photograph this reference stands for is gone from the space, see issue #221.
	/// 
	///  <p>
	///  Derived on every read and never stored: <code>true</code> for a reference (see {@link #ref})
	///  whose content hash the space no longer holds anywhere (deleted, purged, replaced). Such a part
	///  carries nothing but its {@link #name}, its {@link #ref} and the album's own description of it,
	///  is answered to the editors of the album alone, so that they can remove it, and has no
	///  thumbnail.
	///  </p>
	bool missing;

	///  The places this photograph was taken in, from the offline GeoNames gazetteer, see issue #234;
	///  <code>null</code> where there is nothing to say.
	/// 
	///  <p>
	///  Derived on every read from the photograph's {@link #location} (the stored one where the
	///  sidecar has it, else the one read from the file) and <b>never stored</b>: the server clears
	///  this field before an <code>index.json</code> is written, exactly like {@link #faces}. Nothing
	///  is ever retagged: a refreshed gazetteer simply answers differently on the next read.
	///  </p>
	/// 
	///  <p>
	///  <code>null</code> for a photograph without a position, for one taken where no country is (the
	///  open sea), and on a server without a gazetteer. One message rather than a list beside a
	///  string, so that the cleared field is absent from the sidecar rather than written empty.
	///  </p>
	PlaceInfo? places;

	///  Whether this photograph shows its {@link #places place} as its caption where it has no
	///  {@link #comment description}.
	/// 
	///  <p>
	///  {@link PlaceCaption#UNSET} means as its album says, see {@link AlbumInfo#placeCaption};
	///  {@link PlaceCaption#SHOWN} and {@link PlaceCaption#HIDDEN} are the photograph's own word,
	///  whatever the album says. Stored in the sidecar of the album the photograph lies in, and
	///  written like its description, also through a collection or a saved search.
	///  </p>
	PlaceCaption placeCaption;

	///  Whether this is the slim copy of a photograph a search answers, see issue #227: faces and
	///  tags are left out and the places trimmed to what the place line reads; the photograph's own
	///  description, <code>GET &lt;album&gt;/&lt;name&gt;?type=json</code>, has everything.
	/// 
	///  <p>
	///  A search finding ten thousand photographs answers ten thousand parts, and the places are
	///  the bulk of each. The trimmed {@link #places} keep the {@link PlaceKind kinds} the app's
	///  place line (<code>placeLineText</code> in <code>image_properties.dart</code>) reads, each
	///  with its name and kind alone, see <code>PhotoSearch.placeLine</code>; the viewer
	///  fetches the full description when it shows such a part. Derived on every answer and
	///  <b>never stored</b>.
	///  </p>
	bool partial;

	///  Why this file cannot be read, see issue #253; the empty string for every file that can.
	/// 
	///  <p>
	///  A file with the extension of a photograph or a video that the background could not analyse
	///  (a recording cut off before its index, a truncated download) is not left out of its album:
	///  it is answered as a <em>broken</em> part, which carries its {@link #name}, its {@link #kind}
	///  as its extension says it, its {@link #fileSize} and this reason, and nothing that would have
	///  to be read out of the file &mdash; no size in pixels, no date of its own (the file's
	///  modification time stands in), no position. The app shows it as a tile with a broken-picture
	///  icon and its name; its original can be downloaded and deleted, and nothing ever decodes it.
	///  It is left out of a search, of the places, the faces, the duplicates and the covers.
	///  </p>
	/// 
	///  <p>
	///  Derived on every read from the analysis record of the folder, and <b>never stored</b> in the
	///  <code>index.json</code>: the record keys a failure by the file's size and modification time,
	///  so a file that is repaired or replaced is analysed again and becomes an ordinary part.
	///  </p>
	String broken;

	///  The size of the file in bytes, answered for a {@link #broken} part only, see issue #253; the
	///  viewer says it. Derived and never stored.
	int fileSize;

	///  How near this photograph is to the text of a {@link SearchContent} criterion, answered by a
	///  search holding one (issue #257): the weighted cosine of the query's vector to the photograph's
	///  picture and text, above the cut of the content search, so always above <code>0</code>. The
	///  answer is ordered by it, the nearest first; the app keeps that order, also when it groups the
	///  answer again. For a {@link SearchSimilar} criterion it is the cosine of the picture's vector
	///  to the one of the photograph compared with, above the cut of "More like this". <code>0</code>
	///  in every other answer. Derived on every answer and <b>never stored</b>.
	double score;

	/// Creates a ImagePart.
	ImagePart({
			super.previous, 
			super.next, 
			super.home, 
			super.end, 
			super.owner, 
			this.kind = ImageKind.image, 
			this.name = "", 
			this.date = 0, 
			this.width = 0, 
			this.height = 0, 
			this.orientation = Orientation.identity, 
			this.rating = 0, 
			this.privacy = 0, 
			this.comment = "", 
			this.camera = "", 
			this.location, 
			this.group, 
			this.contributor = "", 
			this.contributorLabel = "", 
			this.faces = const [], 
			this.tags = const [], 
			this.raw = "", 
			this.crop, 
			this.poster, 
			this.labels = const [], 
			this.ref, 
			this.missing = false, 
			this.places, 
			this.placeCaption = PlaceCaption.unset, 
			this.partial = false, 
			this.broken = "", 
			this.fileSize = 0, 
			this.score = 0.0, 
	});

	/// Parses a ImagePart from a string source.
	static ImagePart? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a ImagePart instance from the given reader.
	static ImagePart read(JsonReader json) {
		ImagePart result = ImagePart();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "ImagePart";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "kind": {
				kind = readImageKind(json);
				break;
			}
			case "name": {
				name = json.expectString();
				break;
			}
			case "date": {
				date = json.expectInt();
				break;
			}
			case "width": {
				width = json.expectInt();
				break;
			}
			case "height": {
				height = json.expectInt();
				break;
			}
			case "orientation": {
				orientation = readOrientation(json);
				break;
			}
			case "rating": {
				rating = json.expectInt();
				break;
			}
			case "privacy": {
				privacy = json.expectInt();
				break;
			}
			case "comment": {
				comment = json.expectString();
				break;
			}
			case "camera": {
				camera = json.expectString();
				break;
			}
			case "location": {
				location = json.tryNull() ? null : GeoLocation.read(json);
				break;
			}
			case "contributor": {
				contributor = json.expectString();
				break;
			}
			case "contributorLabel": {
				contributorLabel = json.expectString();
				break;
			}
			case "faces": {
				json.expectArray();
				faces = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = FaceInfo.read(json);
						if (value != null) {
							faces.add(value);
						}
					}
				}
				break;
			}
			case "tags": {
				json.expectArray();
				tags = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = FaceTag.read(json);
						if (value != null) {
							tags.add(value);
						}
					}
				}
				break;
			}
			case "raw": {
				raw = json.expectString();
				break;
			}
			case "crop": {
				crop = json.tryNull() ? null : Crop.read(json);
				break;
			}
			case "poster": {
				poster = json.tryNull() ? null : VideoPoster.read(json);
				break;
			}
			case "labels": {
				json.expectArray();
				labels = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = LabelName.read(json);
						if (value != null) {
							labels.add(value);
						}
					}
				}
				break;
			}
			case "ref": {
				ref = json.tryNull() ? null : PhotoRef.read(json);
				break;
			}
			case "missing": {
				missing = json.expectBool();
				break;
			}
			case "places": {
				places = json.tryNull() ? null : PlaceInfo.read(json);
				break;
			}
			case "placeCaption": {
				placeCaption = readPlaceCaption(json);
				break;
			}
			case "partial": {
				partial = json.expectBool();
				break;
			}
			case "broken": {
				broken = json.expectString();
				break;
			}
			case "fileSize": {
				fileSize = json.expectInt();
				break;
			}
			case "score": {
				score = json.expectDouble();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("kind");
		writeImageKind(json, kind);

		json.addKey("name");
		json.addString(name);

		json.addKey("date");
		json.addNumber(date);

		json.addKey("width");
		json.addNumber(width);

		json.addKey("height");
		json.addNumber(height);

		json.addKey("orientation");
		writeOrientation(json, orientation);

		json.addKey("rating");
		json.addNumber(rating);

		json.addKey("privacy");
		json.addNumber(privacy);

		json.addKey("comment");
		json.addString(comment);

		json.addKey("camera");
		json.addString(camera);

		var _location = location;
		if (_location != null) {
			json.addKey("location");
			_location.writeContent(json);
		}

		json.addKey("contributor");
		json.addString(contributor);

		json.addKey("contributorLabel");
		json.addString(contributorLabel);

		json.addKey("faces");
		json.startArray();
		for (var _element in faces) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("tags");
		json.startArray();
		for (var _element in tags) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("raw");
		json.addString(raw);

		var _crop = crop;
		if (_crop != null) {
			json.addKey("crop");
			_crop.writeContent(json);
		}

		var _poster = poster;
		if (_poster != null) {
			json.addKey("poster");
			_poster.writeContent(json);
		}

		json.addKey("labels");
		json.startArray();
		for (var _element in labels) {
			_element.writeContent(json);
		}
		json.endArray();

		var _ref = ref;
		if (_ref != null) {
			json.addKey("ref");
			_ref.writeContent(json);
		}

		json.addKey("missing");
		json.addBool(missing);

		var _places = places;
		if (_places != null) {
			json.addKey("places");
			_places.writeContent(json);
		}

		json.addKey("placeCaption");
		writePlaceCaption(json, placeCaption);

		json.addKey("partial");
		json.addBool(partial);

		json.addKey("broken");
		json.addString(broken);

		json.addKey("fileSize");
		json.addNumber(fileSize);

		json.addKey("score");
		json.addNumber(score);
	}

	@override
	R visitAbstractImage<R, A>(AbstractImageVisitor<R, A> v, A arg) => v.visitImagePart(this, arg);

}

///  The places of an {@link ImagePart}, or why there are none yet, see issue #234.
class PlaceInfo extends _JsonObject {
	///  The GeoNames entries the position lies in or close to, from the largest ({@link PlaceKind#COUNTRY})
	///  to the smallest; empty while {@link #pending} says why.
	List<PlaceTag> tags;

	///  Why there are no tags yet, a sentence the app shows as it stands ("Place names for China are
	///  being loaded."); the empty string where {@link #tags} is the answer.
	String pending;

	/// Creates a PlaceInfo.
	PlaceInfo({
			this.tags = const [], 
			this.pending = "", 
	});

	/// Parses a PlaceInfo from a string source.
	static PlaceInfo? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a PlaceInfo instance from the given reader.
	static PlaceInfo read(JsonReader json) {
		PlaceInfo result = PlaceInfo();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "PlaceInfo";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "tags": {
				json.expectArray();
				tags = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = PlaceTag.read(json);
						if (value != null) {
							tags.add(value);
						}
					}
				}
				break;
			}
			case "pending": {
				pending = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("tags");
		json.startArray();
		for (var _element in tags) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("pending");
		json.addString(pending);
	}

}

///  One GeoNames entry a photograph's position lies in or close to, see issue #234.
/// 
///  <p>
///  An entry and not a string: two places of one name are two ids, so that a filter can later ask
///  for everything in one of them.
///  </p>
class PlaceTag extends _JsonObject {
	///  The GeoNames id; for {@link PlaceKind#COUNTRY} the one <code>countryInfo.txt</code> names.
	int geonameId;

	///  The GeoNames name (its main <code>name</code> column, mostly in Latin script).
	String name;

	///  The level in the hierarchy.
	PlaceKind kind;

	///  The GeoNames feature code, e.g. <code>PPLA2</code>, <code>PRK</code>, <code>PCL</code>.
	String featureCode;

	///  The ISO code of the country the entry belongs to, e.g. <code>DE</code>.
	String country;

	/// Creates a PlaceTag.
	PlaceTag({
			this.geonameId = 0, 
			this.name = "", 
			this.kind = PlaceKind.country, 
			this.featureCode = "", 
			this.country = "", 
	});

	/// Parses a PlaceTag from a string source.
	static PlaceTag? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a PlaceTag instance from the given reader.
	static PlaceTag read(JsonReader json) {
		PlaceTag result = PlaceTag();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "PlaceTag";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "geonameId": {
				geonameId = json.expectInt();
				break;
			}
			case "name": {
				name = json.expectString();
				break;
			}
			case "kind": {
				kind = readPlaceKind(json);
				break;
			}
			case "featureCode": {
				featureCode = json.expectString();
				break;
			}
			case "country": {
				country = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("geonameId");
		json.addNumber(geonameId);

		json.addKey("name");
		json.addString(name);

		json.addKey("kind");
		writePlaceKind(json, kind);

		json.addKey("featureCode");
		json.addString(featureCode);

		json.addKey("country");
		json.addString(country);
	}

}

///  The level of a {@link PlaceTag}, from the largest to the smallest.
enum PlaceKind {
	///  The country.
	country,
	///  The first administrative division: a German state, a US state.
	adm1,
	///  The second: a German Regierungsbezirk, a US county.
	adm2,
	///  The third: a German Kreis.
	adm3,
	///  The fourth: a German Gemeinde.
	adm4,
	///  The populated place: a city, town or village.
	place,
	///  The part of town.
	district,
	///  A named feature close by: a park, lake, mountain, castle, church.
	feature,
}

/// Writes a value of PlaceKind to a JSON stream.
void writePlaceKind(JsonSink json, PlaceKind value) {
	switch (value) {
		case PlaceKind.country: json.addString("COUNTRY"); break;
		case PlaceKind.adm1: json.addString("ADM1"); break;
		case PlaceKind.adm2: json.addString("ADM2"); break;
		case PlaceKind.adm3: json.addString("ADM3"); break;
		case PlaceKind.adm4: json.addString("ADM4"); break;
		case PlaceKind.place: json.addString("PLACE"); break;
		case PlaceKind.district: json.addString("DISTRICT"); break;
		case PlaceKind.feature: json.addString("FEATURE"); break;
		default: throw ("No such literal: " + value.name);
	}
}

/// Reads a value of PlaceKind from a JSON stream.
PlaceKind readPlaceKind(JsonReader json) {
	switch (json.expectString()) {
		case "COUNTRY": return PlaceKind.country;
		case "ADM1": return PlaceKind.adm1;
		case "ADM2": return PlaceKind.adm2;
		case "ADM3": return PlaceKind.adm3;
		case "ADM4": return PlaceKind.adm4;
		case "PLACE": return PlaceKind.place;
		case "DISTRICT": return PlaceKind.district;
		case "FEATURE": return PlaceKind.feature;
		default: return PlaceKind.country;
	}
}

///  Where a part of a collection points to, see {@link ImagePart#ref} and issue #221.
/// 
///  <p>
///  The content hash is the identity: it is what survives a move, a rename of the album and a rename
///  of the file. The path is a hint, the place the photograph was last seen, which is looked at
///  first and refreshed whenever the collection is written; where the hint no longer holds those
///  contents, the space's hash index (issue #118) says where they are now.
///  </p>
class PhotoRef extends _JsonObject {
	///  The SHA-256 of the photograph's contents, lower-case hex.
	String hash;

	///  The photograph's path relative to the space root, <code>/</code>-separated, as last seen.
	String path;

	///  When the reference was made, in milliseconds since the epoch, see issue #307; <code>0</code>
	///  for one made before that was recorded.
	/// 
	///  <p>
	///  What decides which album a referenced original goes to when it is deleted where it lies: the
	///  album of the oldest reference, see <code>ReferencedOriginals</code> on the server. Stored with
	///  the reference and never answered to a client, whose answer carries <code>0</code>; a build
	///  that does not know it reads the reference without it.
	///  </p>
	int created;

	/// Creates a PhotoRef.
	PhotoRef({
			this.hash = "", 
			this.path = "", 
			this.created = 0, 
	});

	/// Parses a PhotoRef from a string source.
	static PhotoRef? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a PhotoRef instance from the given reader.
	static PhotoRef read(JsonReader json) {
		PhotoRef result = PhotoRef();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "PhotoRef";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "hash": {
				hash = json.expectString();
				break;
			}
			case "path": {
				path = json.expectString();
				break;
			}
			case "created": {
				created = json.expectInt();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("hash");
		json.addString(hash);

		json.addKey("path");
		json.addString(path);

		json.addKey("created");
		json.addNumber(created);
	}

}

///  One face found in an {@link ImagePart}, see issue #124.
class FaceInfo extends _JsonObject {
	///  The position of this face among the faces of its image, counting from zero.
	/// 
	///  <p>
	///  What <code>?type=face&amp;face=&lt;index&gt;</code> asks the crop of. It is the position in
	///  {@link ImagePart#faces} as the server found them and is stable while the image and the model
	///  are; a re-detection may renumber them, which is why it is never a name.
	///  </p>
	int index;

	///  The left edge of the face, as a fraction of the image width.
	/// 
	///  <p>
	///  The box is normalised to <code>0..1</code> in the <em>raw raster of the file</em> — the pixels
	///  as they are stored, before the EXIF orientation and before
	///  {@link ImagePart#orientation}. So a rotation the user applies changes nothing stored, and a
	///  client draws the box by applying to it the very transform it applies to the picture.
	///  </p>
	double x;

	///  The top edge of the face, as a fraction of the image height, see {@link #x}.
	double y;

	///  The width of the face, as a fraction of the image width, see {@link #x}.
	double w;

	///  The height of the face, as a fraction of the image height, see {@link #x}.
	double h;

	///  Which group of faces of this album the server believes this face belongs to.
	/// 
	///  <p>
	///  An identifier of the album's clustering, not of a person: it says &quot;these faces are most
	///  likely the same person&quot; and nothing about who that is. It is stable only as far as the
	///  set of faces of the album is; naming a person is issue #125. Empty while the album is not
	///  clustered yet.
	///  </p>
	String cluster;

	///  The person this face is, <code>id</code> of a {@link Person} of the space (issue #125).
	/// 
	///  <p>
	///  Derived on every read from the {@link ImagePart#tags} of the photograph: a detection whose
	///  box overlaps a stored tag is answered that tag's person. Empty when nobody said anything
	///  about this face, and empty for a {@link FaceState#NOT_A_FACE} tag, which is about nobody.
	///  </p>
	/// 
	///  <p>
	///  Always the <em>surviving</em> person: a tag naming a person that was merged into another one
	///  is answered with the one it was merged into, so that a merge never has to rewrite an album,
	///  see {@link Person#id}.
	///  </p>
	/// 
	///  <p>
	///  A suggestion is not a person: what a recogniser believes is issue #127 and will be a field of
	///  its own. This one is somebody's decision and nothing else.
	///  </p>
	String person;

	///  Whether {@link #person} is a confirmation rather than anything else, see {@link #state}.
	/// 
	///  <p>
	///  The plain question the application asks most often &mdash; &quot;may I write this name under
	///  this face?&quot; &mdash; answered without reading the state: <code>true</code> exactly for
	///  {@link FaceState#CONFIRMED}.
	///  </p>
	bool confirmed;

	///  What was decided about this face, {@link FaceState#UNDECIDED} while nothing was (issue #125).
	/// 
	///  <p>
	///  {@link FaceState#REJECTED} says that this face is <em>not</em> {@link #person} &mdash; the
	///  person stands in the answer so that the application can go on hiding the suggestion and issue
	///  #127 never offers it again. {@link FaceState#NOT_A_FACE} is not answered since issue #155:
	///  a face somebody called no face is left out of every answer, so a client only ever sees this
	///  state on a face it has just decided about itself, before it reads the album again.
	///  </p>
	FaceState state;

	///  The named persons this face looks most like, best first, at most two (issue #340).
	/// 
	///  <p>
	///  Guesses, not decisions: the persons of the space with the highest similarity to this face,
	///  whatever that similarity and however close the two are to each other, so that the application
	///  can offer them to be confirmed with one tap. Where there is a suggestion, see {@link #person},
	///  it is the first candidate; the suggestion itself keeps its own, stricter rule (issue #127). A
	///  person this face was {@link FaceState#REJECTED rejected} for is never among them.
	///  </p>
	/// 
	///  <p>
	///  Empty for a {@link FaceState#CONFIRMED confirmed} face, and where the space has no named person
	///  to compare with. Always the <em>surviving</em> person of a merge, see {@link #person}, and no
	///  person twice. Never stored, see {@link ImagePart#faces}.
	///  </p>
	/// 
	///  <p>
	///  <b>Answered where asked for</b> (issue #341): an album answer or a photograph's description
	///  carries them only with the parameter <code>candidates=true</code>, which the screens that show
	///  them send (a face's sheet, the persons editor); they are judged on every such read, every face
	///  against every confirmed face of the space, while the suggestion is kept and only read. Without
	///  the parameter the list is empty, and an application that never sends it shows the suggestion
	///  alone.
	///  </p>
	/// 
	///  <p>
	///  A list of messages, not a list of plain strings: the Dart backend of the model generator
	///  mis-types a <code>repeated string</code> field, see {@link UploadCheck#hashes}.
	///  </p>
	List<FaceCandidate> candidates;

	/// Creates a FaceInfo.
	FaceInfo({
			this.index = 0, 
			this.x = 0.0, 
			this.y = 0.0, 
			this.w = 0.0, 
			this.h = 0.0, 
			this.cluster = "", 
			this.person = "", 
			this.confirmed = false, 
			this.state = FaceState.undecided, 
			this.candidates = const [], 
	});

	/// Parses a FaceInfo from a string source.
	static FaceInfo? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a FaceInfo instance from the given reader.
	static FaceInfo read(JsonReader json) {
		FaceInfo result = FaceInfo();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "FaceInfo";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "index": {
				index = json.expectInt();
				break;
			}
			case "x": {
				x = json.expectDouble();
				break;
			}
			case "y": {
				y = json.expectDouble();
				break;
			}
			case "w": {
				w = json.expectDouble();
				break;
			}
			case "h": {
				h = json.expectDouble();
				break;
			}
			case "cluster": {
				cluster = json.expectString();
				break;
			}
			case "person": {
				person = json.expectString();
				break;
			}
			case "confirmed": {
				confirmed = json.expectBool();
				break;
			}
			case "state": {
				state = readFaceState(json);
				break;
			}
			case "candidates": {
				json.expectArray();
				candidates = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = FaceCandidate.read(json);
						if (value != null) {
							candidates.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("index");
		json.addNumber(index);

		json.addKey("x");
		json.addNumber(x);

		json.addKey("y");
		json.addNumber(y);

		json.addKey("w");
		json.addNumber(w);

		json.addKey("h");
		json.addNumber(h);

		json.addKey("cluster");
		json.addString(cluster);

		json.addKey("person");
		json.addString(person);

		json.addKey("confirmed");
		json.addBool(confirmed);

		json.addKey("state");
		writeFaceState(json, state);

		json.addKey("candidates");
		json.startArray();
		for (var _element in candidates) {
			_element.writeContent(json);
		}
		json.endArray();
	}

}

///  One guess who a face is, see {@link FaceInfo#candidates}.
class FaceCandidate extends _JsonObject {
	///  The person, <code>id</code> of a {@link Person} of the space.
	String person;

	/// Creates a FaceCandidate.
	FaceCandidate({
			this.person = "", 
	});

	/// Parses a FaceCandidate from a string source.
	static FaceCandidate? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a FaceCandidate instance from the given reader.
	static FaceCandidate read(JsonReader json) {
		FaceCandidate result = FaceCandidate();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "FaceCandidate";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "person": {
				person = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("person");
		json.addString(person);
	}

}

///  What somebody decided about one face, see {@link FaceTag} and issue #125.
/// 
///  <p>
///  A rejection is a decision too: without it, a suggestion that was turned down would come back at
///  the next pass.
///  </p>
enum FaceState {
	///  Nothing was decided about this face.
	/// 
	///  <p>
	///  The first constant and therefore what a {@link FaceInfo} of an untouched detection answers,
	///  and what a client that does not know a value reads.
	///  </p>
	/// 
	///  <p>
	///  Stored since issue #155, and then only on a region somebody marked by hand: a stored
	///  tag ({@link FaceTag}) in this state says "there is a face here and nobody has said who it is" &mdash;
	///  what a hand-marked face falls back to when its decision is forgotten, and what a marked region
	///  the detector finds nothing in is stored as. An album written before issue #155 holds no such
	///  tag.
	///  </p>
	/// 
	///  <p>
	///  In a {@link FaceAssignment} it means <em>forget the decision on this face</em> (issue #138):
	///  on a detection the stored tag is removed and the face goes back to being a plain detection,
	///  which issue #127 may suggest for again; on a hand-marked face the region stays, undecided. It
	///  is the one way back out of a decision &mdash; every other state replaces one. With a box that
	///  meets none of the answered faces it means <em>mark a region here</em> (issue #155): the server
	///  looks for a face in the original around the box and stores what it finds, or the box itself
	///  as an undecided region where it finds nothing.
	///  </p>
	undecided,
	///  This face is {@link FaceTag#person}: somebody said so.
	confirmed,
	///  This face is <em>not</em> {@link FaceTag#person}: somebody said so.
	/// 
	///  <p>
	///  The person stands in the tag, because that is what was rejected. A face may carry only one
	///  decision at a time, so a rejection is replaced by a confirmation when somebody names the
	///  face after all.
	///  </p>
	rejected,
	///  There is no face here at all: what the detector found is a false positive.
	/// 
	///  <p>
	///  Since issue #155 this removes the region from every answer: a detection carrying such a tag
	///  is stored as that statement and no longer answered, and a hand-marked region called no face
	///  is removed from the album outright. Marking the spot again replaces the tag and brings the
	///  region back.
	///  </p>
	notAFace,
}

/// Writes a value of FaceState to a JSON stream.
void writeFaceState(JsonSink json, FaceState value) {
	switch (value) {
		case FaceState.undecided: json.addString("UNDECIDED"); break;
		case FaceState.confirmed: json.addString("CONFIRMED"); break;
		case FaceState.rejected: json.addString("REJECTED"); break;
		case FaceState.notAFace: json.addString("NOT_A_FACE"); break;
		default: throw ("No such literal: " + value.name);
	}
}

/// Reads a value of FaceState from a JSON stream.
FaceState readFaceState(JsonReader json) {
	switch (json.expectString()) {
		case "UNDECIDED": return FaceState.undecided;
		case "CONFIRMED": return FaceState.confirmed;
		case "REJECTED": return FaceState.rejected;
		case "NOT_A_FACE": return FaceState.notAFace;
		default: return FaceState.undecided;
	}
}

///  What somebody said about one face of one photograph, stored in the album, see issue #125.
/// 
///  <p>
///  The box is the detector's box <em>as it stood when the tag was made</em>, copied out of the
///  {@link FaceInfo} the tagging request named and written in the same frame: normalised to
///  <code>0..1</code> in the raw raster of the file, before the EXIF orientation and before
///  {@link ImagePart#orientation}. So the tag outlives the cache it came from, the model that found
///  it and any rotation the user applies; a later detection is matched to it by the overlap of the
///  two boxes.
///  </p>
class FaceTag extends _JsonObject {
	///  The left edge of the face, as a fraction of the image width, see {@link FaceInfo#x}.
	double x;

	///  The top edge of the face, as a fraction of the image height, see {@link FaceInfo#x}.
	double y;

	///  The width of the face, as a fraction of the image width, see {@link FaceInfo#x}.
	double w;

	///  The height of the face, as a fraction of the image height, see {@link FaceInfo#x}.
	double h;

	///  The {@link Person#id} this decision is about; empty for {@link FaceState#NOT_A_FACE}.
	/// 
	///  <p>
	///  Stored as the person's own id at the moment of the tagging. A person that is merged into
	///  another one afterwards keeps this album untouched: the read path resolves the id through the
	///  {@link Person#aliases} of the register, see {@link FaceInfo#person}.
	///  </p>
	String person;

	///  What was decided.
	/// 
	///  <p>
	///  Undecided ({@link FaceState#UNDECIDED}) only on a region somebody marked by hand and nobody
	///  decided about (issue #155), see there; before that issue a stored tag was never undecided.
	///  </p>
	FaceState state;

	/// Creates a FaceTag.
	FaceTag({
			this.x = 0.0, 
			this.y = 0.0, 
			this.w = 0.0, 
			this.h = 0.0, 
			this.person = "", 
			this.state = FaceState.undecided, 
	});

	/// Parses a FaceTag from a string source.
	static FaceTag? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a FaceTag instance from the given reader.
	static FaceTag read(JsonReader json) {
		FaceTag result = FaceTag();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "FaceTag";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "x": {
				x = json.expectDouble();
				break;
			}
			case "y": {
				y = json.expectDouble();
				break;
			}
			case "w": {
				w = json.expectDouble();
				break;
			}
			case "h": {
				h = json.expectDouble();
				break;
			}
			case "person": {
				person = json.expectString();
				break;
			}
			case "state": {
				state = readFaceState(json);
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("x");
		json.addNumber(x);

		json.addKey("y");
		json.addNumber(y);

		json.addKey("w");
		json.addNumber(w);

		json.addKey("h");
		json.addNumber(h);

		json.addKey("person");
		json.addString(person);

		json.addKey("state");
		writeFaceState(json, state);
	}

}

///  Values of a JPEG orientation tag.
/// 
///  <pre>
///    1        2       3      4         5            6           7          8
/// 
///  888888  888888      88  88      8888888888  88                  88  8888888888
///  88          88      88  88      88  88      88  88          88  88      88  88
///  8888      8888    8888  8888    88          8888888888  8888888888          88
///  88          88      88  88
///  88          88  888888  888888
///  </pre>
/// 
///  @see "http://sylvana.net/jpegcrop/exif_orientation.html"
enum Orientation {
	///  No transformation, use raw image data from top to bottom and left to right.
	/// 
	///  <pre>
	///  Value	0th Row		0th Column
	///  1		top			left side
	///  </pre>
	identity,
	///  <pre>
	///  Value: 2
	///  0th Row: top
	///  0th Column: right side
	///  </pre>
	flipH,
	///  <pre>
	///  Value: 3 
	///  0th Row: bottom
	///  0th Column: right side
	///  </pre>
	rot180,
	///  <pre>
	///  Value: 4
	///  0th Row: bottom 
	///  0th Column: left side
	///  </pre>
	flipV,
	///  <pre>
	///  Value: 5
	///  0th Row: left side
	///  0th Column: top
	///  </pre>
	rotLFlipV,
	///  <pre>
	///  Value: 6
	///  0th Row: right side
	///  0th Column: top
	///  </pre>
	rotL,
	///  <pre>
	///  Value: 7
	///  0th Row: right side
	///  0th Column: bottom
	///  </pre>
	rotLFlipH,
	///  <pre>
	///  Value: 8
	///  0th Row: left side
	///  0th Column: bottom
	///  </pre>
	rotR,
}

/// Writes a value of Orientation to a JSON stream.
void writeOrientation(JsonSink json, Orientation value) {
	switch (value) {
		case Orientation.identity: json.addString("IDENTITY"); break;
		case Orientation.flipH: json.addString("FLIP_H"); break;
		case Orientation.rot180: json.addString("ROT_180"); break;
		case Orientation.flipV: json.addString("FLIP_V"); break;
		case Orientation.rotLFlipV: json.addString("ROT_L_FLIP_V"); break;
		case Orientation.rotL: json.addString("ROT_L"); break;
		case Orientation.rotLFlipH: json.addString("ROT_L_FLIP_H"); break;
		case Orientation.rotR: json.addString("ROT_R"); break;
		default: throw ("No such literal: " + value.name);
	}
}

/// Reads a value of Orientation from a JSON stream.
Orientation readOrientation(JsonReader json) {
	switch (json.expectString()) {
		case "IDENTITY": return Orientation.identity;
		case "FLIP_H": return Orientation.flipH;
		case "ROT_180": return Orientation.rot180;
		case "FLIP_V": return Orientation.flipV;
		case "ROT_L_FLIP_V": return Orientation.rotLFlipV;
		case "ROT_L": return Orientation.rotL;
		case "ROT_L_FLIP_H": return Orientation.rotLFlipH;
		case "ROT_R": return Orientation.rotR;
		default: return Orientation.identity;
	}
}

///  How a {@link ListingInfo} files the albums that land in it, see {@link ListingInfo#placement}.
/// 
///  <p>
///  A folder named after a year or a month is an ordinary folder: it is created on demand and carries
///  no rule of its own.
///  </p>
enum Placement {
	///  Nothing is filed: an album stays where it was created or moved to.
	none,
	///  An album with a date lands in a folder named after its year (<code>2020</code>).
	byYear,
	///  An album with a date lands in a folder named after its month, inside its year folder
	///  (<code>2020/2020-05</code>).
	/// 
	///  <p>
	///  The month folder names its year too, so that it reads on its own and sorts anywhere. An album
	///  whose date is only known to the year (its folder is named <code>2020 Trip</code>) lands in the
	///  year folder itself: the server does not invent a month it was not told.
	///  </p>
	byYearMonth,
}

/// Writes a value of Placement to a JSON stream.
void writePlacement(JsonSink json, Placement value) {
	switch (value) {
		case Placement.none: json.addString("NONE"); break;
		case Placement.byYear: json.addString("BY_YEAR"); break;
		case Placement.byYearMonth: json.addString("BY_YEAR_MONTH"); break;
		default: throw ("No such literal: " + value.name);
	}
}

/// Reads a value of Placement from a JSON stream.
Placement readPlacement(JsonReader json) {
	switch (json.expectString()) {
		case "NONE": return Placement.none;
		case "BY_YEAR": return Placement.byYear;
		case "BY_YEAR_MONTH": return Placement.byYearMonth;
		default: return Placement.none;
	}
}

///  What a {@link FolderInfo} of a listing stands for, see {@link FolderInfo#kind} and issue #133.
/// 
///  <p>
///  The kind is derived from the disk on every read, exactly like {@link FolderInfo#effectiveDate}:
///  the folder's own sidecar says it ({@link AlbumInfo} or {@link ListingInfo}), and a folder without
///  one is what the server would answer for it — an album as soon as it holds images.
///  </p>
/// 
///  <p>
///  {@link #ALBUM} is the first constant and therefore the value a listing from a server that does
///  not know this field yet reads as: such a listing behaves exactly as it did before, every entry
///  an album.
///  </p>
enum FolderKind {
	///  The entry is an album: a folder of photographs, and the only kind that has a date.
	album,
	///  The entry is a folder of folders: it holds albums (and further folders), and it has no date
	///  of its own.
	/// 
	///  <p>
	///  Such a folder still carries an {@link FolderInfo#effectiveDate}, because that is what the
	///  listing is sorted by — a folder named <code>2026</code> sorts with the year it names. It is a
	///  sort key and not a day anything happened on, so nothing shows it as a date, see issue #133.
	///  </p>
	folder,
	///  The entry is the inbox of the space (see {@link AlbumKind#INBOX}).
	/// 
	///  <p>
	///  Since issue #226 no listing answers it: the inbox is reached through {@link AuthInfo#inbox},
	///  never as a tile. The constant stays so that a listing of an older server still reads.
	///  </p>
	inbox,
	///  The entry is an album holding references to photographs of other albums (see
		///  {@link ImagePart#ref}, issues #221 and #307), a {@link AlbumKind#COLLECTION collection} among
	///  them. The app shows it as an album; what sets it apart is that a listing carries no
	///  {@link FolderInfo#imageCount count} for it, see there.
	collection,
	///  The entry is a saved search (see {@link AlbumKind#SEARCH}, issue #227): an album showing the
	///  photographs that match its query, evaluated whenever it is opened.
	search,
}

/// Writes a value of FolderKind to a JSON stream.
void writeFolderKind(JsonSink json, FolderKind value) {
	switch (value) {
		case FolderKind.album: json.addString("ALBUM"); break;
		case FolderKind.folder: json.addString("FOLDER"); break;
		case FolderKind.inbox: json.addString("INBOX"); break;
		case FolderKind.collection: json.addString("COLLECTION"); break;
		case FolderKind.search: json.addString("SEARCH"); break;
		default: throw ("No such literal: " + value.name);
	}
}

/// Reads a value of FolderKind from a JSON stream.
FolderKind readFolderKind(JsonReader json) {
	switch (json.expectString()) {
		case "ALBUM": return FolderKind.album;
		case "FOLDER": return FolderKind.folder;
		case "INBOX": return FolderKind.inbox;
		case "COLLECTION": return FolderKind.collection;
		case "SEARCH": return FolderKind.search;
		default: return FolderKind.album;
	}
}

///  {@link Resource} describing collection {@link FolderInfo}s found in a directory.
class ListingInfo extends FolderResource {
	///  The title to display for this {@link ListingInfo}.
	String title;

	///  How this folder files what lands in it, see issue #48.
	/// 
	///  <p>
	///  Stored in this folder's own <code>index.json</code>. The rule places, it does not police: it
	///  is applied to an album created in this folder and to an entry moved into it, and to what is
	///  already here only when the owner asks for it (<code>&lt;folder&gt;/?action=place</code>).
	///  Whatever is filed by hand afterwards stays where it was put.
	///  </p>
	Placement placement;

	///  The name of the child entry whose picture stands for this folder, see issue #110.
	/// 
	///  <p>
	///  A folder of folders holds no photograph of its own, so it can only be shown by one that
	///  lies below it. Which one is a statement of the author and nothing the server guesses: this
	///  field names a direct child of this folder — an album, whose
	///  {@link AlbumInfo#getIndexPicture() index picture} is taken, or a further folder, which is
	///  asked the same question again. The empty string is the answer "none", and then the folder is
	///  drawn with the folder icon as it always was.
	///  </p>
	/// 
	///  <p>
	///  Stored in this folder's own <code>index.json</code> beside the {@link #getPlacement()
	///  placement rule}, and written by the ordinary sidecar <code>PUT</code>. What is derived from
	///  it is the {@link FolderInfo#getIndexPicture() cover} of the tile this folder is shown with,
	///  whose {@link ThumbnailInfo#getImage() image} then carries the path from this folder down to
	///  the photograph (<code>A/a.jpg</code>). A choice that leads nowhere — a child that is gone,
	///  one without a sidecar, one that shows no picture — is simply no picture; nothing fails and
	///  nothing is rewritten.
	///  </p>
	String index;

	///  Whether this folder stands out in the folder above it, see issue #239.
	/// 
	///  <p>
	///  The counterpart of {@link AlbumInfo#starred} for a folder of folders (a holiday made of
	///  several albums): stored in this folder's own <code>index.json</code> beside its
	///  {@link #title}, and answered on its tile in the listing above ({@link FolderInfo#starred}).
	///  A folder without a sidecar is not starred; starring it is what writes one.
	///  </p>
	bool starred;

	///  Description of the folders within this {@link ListingInfo}.
	List<FolderInfo> folders;

	/// Creates a ListingInfo.
	ListingInfo({
			super.path, 
			super.rights, 
			this.title = "", 
			this.placement = Placement.none, 
			this.index = "", 
			this.starred = false, 
			this.folders = const [], 
	});

	/// Parses a ListingInfo from a string source.
	static ListingInfo? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a ListingInfo instance from the given reader.
	static ListingInfo read(JsonReader json) {
		ListingInfo result = ListingInfo();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "ListingInfo";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "title": {
				title = json.expectString();
				break;
			}
			case "placement": {
				placement = readPlacement(json);
				break;
			}
			case "index": {
				index = json.expectString();
				break;
			}
			case "starred": {
				starred = json.expectBool();
				break;
			}
			case "folders": {
				json.expectArray();
				folders = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = FolderInfo.read(json);
						if (value != null) {
							folders.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("title");
		json.addString(title);

		json.addKey("placement");
		writePlacement(json, placement);

		json.addKey("index");
		json.addString(index);

		json.addKey("starred");
		json.addBool(starred);

		json.addKey("folders");
		json.startArray();
		for (var _element in folders) {
			_element.writeContent(json);
		}
		json.endArray();
	}

	@override
	R visitFolderResource<R, A>(FolderResourceVisitor<R, A> v, A arg) => v.visitListingInfo(this, arg);

}

///  Part of a {@link ListingInfo} describing a reference to a single album directory.
class FolderInfo extends _JsonObject {
	///  The directory name of this {@link FolderInfo}.
	String name;

	///  The title of the {@link AlbumInfo} referenced by this {@link FolderInfo}.
	String title;

	///  The subtitle of the {@link AlbumInfo} referenced by this {@link FolderInfo}.
	String subTitle;

	///  The date this folder is sorted by in its {@link ListingInfo}, in milliseconds since the epoch,
	///  <code>0</code> when nothing cheap says when it happened.
	/// 
	///  <p>
	///  Read from the folder's own sidecar (an explicit {@link AlbumInfo#date}) and from the folder
	///  name, and from nothing else: building a listing never opens the images of the albums it shows.
	///  An album with neither therefore carries <code>0</code> here although the album itself answers
	///  with an {@link AlbumInfo#effectiveDate} derived from its images; that is what a listing of a
	///  thousand albums costs, see issue #48.
	///  </p>
	int effectiveDate;

	///  Whether this entry is an album or a folder of folders, see issue #133.
	/// 
	///  <p>
	///  Derived on every read like {@link #effectiveDate} and never stored in a sidecar: what a
	///  folder is, is a question about the disk, and the answer is rebuilt whenever the listing is.
	///  </p>
	/// 
	///  <p>
	///  The one thing that tells a reader whether {@link #effectiveDate} is a date to show or merely
	///  the key this entry is sorted by: only an album happened on a day.
	///  </p>
	FolderKind kind;

	///  How many photographs an album or the inbox holds, as the caller is shown them; <code>0</code>
	///  for a collection, a saved search and a folder of folders, see issue #137 and issue #286.
	/// 
	///  <p>
	///  What opening the folder would show, counted without opening a single image file (the rule
		///  {@link #effectiveDate} is bound by too): an album's own sidecar completed by the record the
	///  background keeps of its folder, so that a file the sidecar does not mention counts as well;
	///  the members of an {@link ImageGroup} are counted one by one, a raw and the JPEG of its name
	///  once. A folder the background has not recorded yet answers what its sidecar lists.
	///  </p>
	/// 
	///  <p>
	///  An album's count is what the caller may see of it: narrowed to the photographs shown at the
	///  caller's clearance, rating floor and label, so that a guest never learns how many private
	///  photographs an album holds. The narrowing reads the album's sidecar and record, never the
	///  album as the cache holds it: a listing loads no album for a number.
	///  </p>
	/// 
	///  <p>
	///  <b>An album holding references is not counted in a listing</b> ({@link FolderKind#COLLECTION}):
	///  its count is its references resolved for the caller, and resolving them asks every album they
	///  point into &mdash; too much for a number on every tile of every listing. Nor is a saved search, which would have to be run, nor a folder
	///  of folders, which would have to be walked. Where a client wants such a number it asks the
	///  folder itself, <code>?type=image-count</code> (see {@link ImageCount}), when it is about to
	///  show it.
	///  </p>
	/// 
	///  <p>
	///  The inbox is the exception: its count is the pile of work left, whoever looks. A member who
	///  may only {@link #kind contribute} is answered the whole inbox's count although they are shown
	///  their own contributions inside it (issue #135). The sidecar knows no contributors &mdash; the
	///  hash sidecar does &mdash; so a count of one's own would cost a second file per entry of every
	///  listing, and the number the tile shows is "this much is waiting here", which is true for
	///  everybody.
	///  </p>
	int imageCount;

	///  The picture this entry is shown with, <code>null</code> where it is shown with none.
	/// 
	///  <p>
	///  For an album, the index picture of the {@link AlbumInfo} referenced by this
	///  {@link FolderInfo}, and its {@link ThumbnailInfo#getImage() image} is the file name of a
	///  photograph lying in that album.
	///  </p>
	/// 
	///  <p>
	///  For a folder of folders, the picture of the child the folder
	///  {@link ListingInfo#getIndex() chose}, and then the image is the <em>path</em> from this
	///  entry down to the photograph (<code>A/a.jpg</code>), with the crop and the
	///  {@link ThumbnailInfo#getOrientation() frame} of the album it comes from, see issue #110. The
	///  address the client builds is the same either way — <code>&lt;listing&gt;/&lt;name&gt;/&lt;
	///  image&gt;</code> — because the extra segments are part of the image.
	///  </p>
	ThumbnailInfo? indexPicture;

	///  The album this entry is a link to, in its owner's coordinates, see issue #50.
	/// 
	///  <p>
	///  Empty for an ordinary folder on disk, and <code>~&lt;owner&gt;/&lt;path&gt;</code> for a link:
	///  a shared album somebody granted the caller a right on, showing in the caller's own tree under
	///  the {@link #name} the caller gave it. Everything else this tile carries (its {@link #title},
		///  its {@link #subTitle}, its {@link #indexPicture} and its {@link #effectiveDate}) is read from
	///  the target, so a link looks like what it points at.
	///  </p>
	/// 
	///  <p>
	///  The link is what the app marks the tile as shared with and what it names the owner from; it
	///  is never a path the app has to follow. Navigating into a link is ordinary navigation:
	///  <code>&lt;listing&gt;/&lt;name&gt;/</code> resolves through the link on the server, so the URL
	///  the app shows stays the viewer's own path. This is the canonical form a share link and a
	///  copied URL use, see issue #49.
	///  </p>
	/// 
	///  <p>
	///  Derived on every read like {@link FolderResource#rights}, and never stored in a sidecar: a
	///  link lives in the folder's <code>.links.json</code>, not in its <code>index.json</code>.
	///  </p>
	String link;

	///  Whether this entry is starred, see issue #239: the app draws its tile 2&times;2.
	/// 
	///  <p>
	///  Read from the entry's own sidecar at listing time like its {@link #title}
	///  ({@link AlbumInfo#starred} for an album or a collection, {@link ListingInfo#starred} for a
	///  folder of folders), never stored in the listing's sidecar: the entries of a listing are
	///  cleared before it is written. An entry without a sidecar is not starred.
	///  </p>
	bool starred;

	/// Creates a FolderInfo.
	FolderInfo({
			this.name = "", 
			this.title = "", 
			this.subTitle = "", 
			this.effectiveDate = 0, 
			this.kind = FolderKind.album, 
			this.imageCount = 0, 
			this.indexPicture, 
			this.link = "", 
			this.starred = false, 
	});

	/// Parses a FolderInfo from a string source.
	static FolderInfo? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a FolderInfo instance from the given reader.
	static FolderInfo read(JsonReader json) {
		FolderInfo result = FolderInfo();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "FolderInfo";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "name": {
				name = json.expectString();
				break;
			}
			case "title": {
				title = json.expectString();
				break;
			}
			case "subTitle": {
				subTitle = json.expectString();
				break;
			}
			case "effectiveDate": {
				effectiveDate = json.expectInt();
				break;
			}
			case "kind": {
				kind = readFolderKind(json);
				break;
			}
			case "imageCount": {
				imageCount = json.expectInt();
				break;
			}
			case "indexPicture": {
				indexPicture = json.tryNull() ? null : ThumbnailInfo.read(json);
				break;
			}
			case "link": {
				link = json.expectString();
				break;
			}
			case "starred": {
				starred = json.expectBool();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("name");
		json.addString(name);

		json.addKey("title");
		json.addString(title);

		json.addKey("subTitle");
		json.addString(subTitle);

		json.addKey("effectiveDate");
		json.addNumber(effectiveDate);

		json.addKey("kind");
		writeFolderKind(json, kind);

		json.addKey("imageCount");
		json.addNumber(imageCount);

		var _indexPicture = indexPicture;
		if (_indexPicture != null) {
			json.addKey("indexPicture");
			_indexPicture.writeContent(json);
		}

		json.addKey("link");
		json.addString(link);

		json.addKey("starred");
		json.addBool(starred);
	}

}

///  What <code>&lt;folder&gt;/?type=image-count</code> answers, see issue #286: how many photographs
///  the caller is shown on opening the folder.
/// 
///  <p>
///  The number {@link FolderInfo#imageCount} gives where a listing can afford it, asked of one
///  folder on demand where it cannot &mdash; a collection, whose references are resolved for the
///  caller exactly as opening it resolves them, a gone photograph left out. An album answers what
///  the caller is shown of it, an inbox what the caller is shown of it (a contributor their own
///  contributions), a saved search its matches for the caller, a folder of folders <code>0</code>:
///  opening it shows no photograph of its own.
///  </p>
/// 
///  <p>
///  Asked as opening the folder is asked: a caller who may not open the folder is refused, with the
///  same reason, and never told a number.
///  </p>
class ImageCount extends _JsonObject {
	///  How many photographs opening the folder shows the caller.
	int count;

	/// Creates a ImageCount.
	ImageCount({
			this.count = 0, 
	});

	/// Parses a ImageCount from a string source.
	static ImageCount? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a ImageCount instance from the given reader.
	static ImageCount read(JsonReader json) {
		ImageCount result = ImageCount();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "ImageCount";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "count": {
				count = json.expectInt();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("count");
		json.addNumber(count);
	}

}

///  Part of a {@link FolderInfo} describing the thumbnail image for displaying this folder in a {@link ListingInfo}.
class ThumbnailInfo extends _JsonObject {
	///  Name of the image to use as thumbnail.
	String image;

	///  The factor to scale the original image for producing the thumbnail image.
	double scale;

	///  The translation in X to apply to the the original image for producing the thumbnail image.
	double tx;

	///  The translation in Y to apply to the the original image for producing the thumbnail image.
	double ty;

	///  The {@link Orientation} the crop was made in, and the one to apply to the server's rendition
	///  before the crop transform, see issue #115.
	/// 
	///  <p>
	///  A rendition the server makes is upright by the <em>file</em>; the rotation an author stored
	///  beside the image ({@link ImagePart#getOrientation()}) is applied on top of it by the client.
	///  A crop is therefore only meaningful together with the orientation it was framed in: the
	///  {@link #getScale() scale} and the {@link #getTx() offsets} are measured in the frame this
	///  field names, and the tile turns the rendition by it before applying them.
	///  </p>
	/// 
	///  <p>
	///  Absent in every sidecar written before this field existed, which reads as
	///  {@link Orientation#IDENTITY} — the frame such a crop was made in.
	///  </p>
	Orientation orientation;

	///  The region of the image's rendition a tile of this picture asks for, <code>null</code> for
	///  the whole rendition, see issue #212.
	/// 
	///  <p>
	///  The {@link ImagePart#getCrop() crop} of the photograph, in the frame of the server's rendition
	///  (the file upright, the stored {@link ImagePart#getOrientation() orientation} not applied), so
	///  that the listing can ask for <code>?type=tn&amp;crop=&hellip;</code> without knowing the
	///  photograph's part. <b>Derived</b> by the server where it builds the cover of a listing entry
	///  and never stored: the album picture's {@link #getScale() scale} and {@link #getTx() offsets}
	///  are measured on the cropped picture.
	///  </p>
	Crop? crop;

	///  The moment of the video a tile of this picture shows, <code>null</code> for the video's first
	///  frame and for every photograph, see issue #285.
	/// 
	///  <p>
	///  The {@link ImagePart#getPoster() poster} of the video, so that the listing can ask for
	///  <code>?type=tn&amp;poster=&hellip;</code> without knowing the video's part. <b>Derived</b> by
	///  the server where it builds the cover of a listing entry and never stored, exactly like
	///  {@link #getCrop() crop}.
	///  </p>
	VideoPoster? poster;

	///  The title of the album the picture comes from, on the cover of a folder of folders, see
	///  issue #338.
	/// 
	///  <p>
	///  The album's {@link AlbumInfo#getTitle() title} as its own tile shows it, its folder name where
	///  it has none, so that the app can name the album over the picture of a year that is shown by
	///  one of its albums. Set only on the {@link FolderInfo#getIndexPicture() cover} of a
	///  {@link FolderKind#FOLDER folder of folders}, whatever number of folders lie between it and the
	///  album; empty on an album's own picture and everywhere else. It travels with the picture: a
	///  caller who may not see the picture is shown neither.
	///  </p>
	/// 
	///  <p>
	///  <b>Derived</b> by the server where it builds the cover of a listing entry and never stored,
	///  exactly like {@link #getCrop() crop}.
	///  </p>
	String album;

	/// Creates a ThumbnailInfo.
	ThumbnailInfo({
			this.image = "", 
			this.scale = 0.0, 
			this.tx = 0.0, 
			this.ty = 0.0, 
			this.orientation = Orientation.identity, 
			this.crop, 
			this.poster, 
			this.album = "", 
	});

	/// Parses a ThumbnailInfo from a string source.
	static ThumbnailInfo? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a ThumbnailInfo instance from the given reader.
	static ThumbnailInfo read(JsonReader json) {
		ThumbnailInfo result = ThumbnailInfo();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "ThumbnailInfo";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "image": {
				image = json.expectString();
				break;
			}
			case "scale": {
				scale = json.expectDouble();
				break;
			}
			case "tx": {
				tx = json.expectDouble();
				break;
			}
			case "ty": {
				ty = json.expectDouble();
				break;
			}
			case "orientation": {
				orientation = readOrientation(json);
				break;
			}
			case "crop": {
				crop = json.tryNull() ? null : Crop.read(json);
				break;
			}
			case "poster": {
				poster = json.tryNull() ? null : VideoPoster.read(json);
				break;
			}
			case "album": {
				album = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("image");
		json.addString(image);

		json.addKey("scale");
		json.addNumber(scale);

		json.addKey("tx");
		json.addNumber(tx);

		json.addKey("ty");
		json.addNumber(ty);

		json.addKey("orientation");
		writeOrientation(json, orientation);

		var _crop = crop;
		if (_crop != null) {
			json.addKey("crop");
			_crop.writeContent(json);
		}

		var _poster = poster;
		if (_poster != null) {
			json.addKey("poster");
			_poster.writeContent(json);
		}

		json.addKey("album");
		json.addString(album);
	}

}

///  {@link Resource} that produced a server-side error while loading.
class ErrorInfo extends Resource {
	///  The error message.
	String message;

	///  What a personal share link needs to know before it lets the caller in, see issue #198.
	/// 
	///  <p>
	///  Set on the <code>401</code>/<code>403</code> a personal link answers a caller it does not
	///  recognise; <code>null</code> on every other refusal. It rides on the {@link ErrorInfo} rather
	///  than being a kind of its own, so that every client keeps reading the {@link #message}.
	///  </p>
	IdentifyRequired? identify;

	/// Creates a ErrorInfo.
	ErrorInfo({
			this.message = "", 
			this.identify, 
	});

	/// Parses a ErrorInfo from a string source.
	static ErrorInfo? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a ErrorInfo instance from the given reader.
	static ErrorInfo read(JsonReader json) {
		ErrorInfo result = ErrorInfo();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "ErrorInfo";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "message": {
				message = json.expectString();
				break;
			}
			case "identify": {
				identify = json.tryNull() ? null : IdentifyRequired.read(json);
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("message");
		json.addString(message);

		var _identify = identify;
		if (_identify != null) {
			json.addKey("identify");
			_identify.writeContent(json);
		}
	}

	@override
	R visitResource<R, A>(ResourceVisitor<R, A> v, A arg) => v.visitErrorInfo(this, arg);

}

///  Request to issue a device token, sent to <code>&lt;data&gt;/?action=pair</code>.
class PairRequest extends _JsonObject {
	///  The pairing secret the server was started with; retired by issue #89.
	/// 
	///  <p>
	///  There is no pairing secret any more: the server issues an ordinary single-use
	///  {@link #deviceCode} for the administrator of a space that has no signed-in device yet and
	///  prints it at start-up. The field is read for one release and a request carrying it — and no
	///  {@link #deviceCode} — is answered <code>410 Gone</code> with an {@link ErrorInfo} naming the
	///  code, so that an app that was not updated says something useful instead of failing silently.
	///  </p>
	String secret;

	///  The name the device announces itself with.
	String deviceName;

	///  The name of the user signing in, empty where the code already says who.
	/// 
	///  <p>
	///  A {@link #deviceCode} names its own user, so the name is not a choice but a check: a name
	///  that is not the code's user is refused. The one exception is a code for a user who has
	///  <em>no name yet</em> — the seat code the server prints for the administrator of a fresh
	///  space (issue #89), and the code of an invitation. There the name is what the user will be
	///  known by in the space, it must be free, and a pairing without it is refused
	///  <code>400</code> so that the app can ask for one.
	///  </p>
	/// 
	///  <p>
	///  With an {@link #invitation} it is the name of the user to create, which must be free and must
	///  pass the server's name rule; it is not optional there.
	///  </p>
	String userName;

	///  The token of an {@link Invitation}; an alias of {@link #deviceCode}, retired by issue #89.
	/// 
	///  <p>
	///  An invitation is a pending user carrying a code: the user is created when the invitation is
	///  issued and the link carries the single-use code that adds their first device, so accepting
	///  an invitation is the ordinary pairing and the token belongs in {@link #deviceCode}. This
	///  field is read for one release &mdash; a request carrying it and no {@link #deviceCode} is
	///  redeemed exactly as if it had carried one &mdash; so that an app from before the change
	///  keeps joining.
	///  </p>
	String invitation;

	///  The code shown on a device that is already signed in, see {@link DeviceCodeCreated} (issue #65).
	/// 
	///  <p>
	///  Adding a further device of one's own: the code is typed on the new device and pairs it as the
	///  <em>same user</em> as the device that showed it, which is exactly what an
	///  {@link #invitation} must never do. It is no link and no bearer — it travels in this one
	///  request and nowhere else — it lives ten minutes and it works once. Spelled with or without
	///  the dash the other device shows, in any case.
	///  </p>
	/// 
	///  <p>
	///  Since issue #89 this is the one way a device is signed in: the seat code the server prints
	///  for the administrator of a space that has no device yet, a code from a device of one's own,
	///  and the recovery code an administrator makes for somebody who lost theirs are all the same
	///  single-use secret with the same lifetime, told apart only by who issued them.
	///  </p>
	/// 
	///  <p>
	///  Empty in every other request. A request carrying an {@link #invitation} as well is read as an
	///  invitation; one carrying a {@link #secret} as well is read as a device code, and a
	///  {@link #userName} naming somebody other than the code's user is refused.
	///  </p>
	String deviceCode;

	///  A code of the member's authenticator app, see issue #233: with {@link #userName} naming the
	///  member, the way a member signs a new browser in where no device of theirs is at hand.
	/// 
	///  <p>
	///  The rules of a contact's code (issue #208): the app must have been confirmed, a code works
	///  once, and five wrong codes within fifteen minutes lock the name for fifteen minutes. An
	///  unknown name is answered exactly like a wrong code. Read only where {@link #deviceCode} is
	///  empty; success is what redeeming a code is &mdash; a new device of that member, answered as a
	///  {@link PairResponse}.
	///  </p>
	String totpCode;

	///  A member's passkey, see issue #233: the answer to the ceremony
	///  <code>?action=passkey-start</code> starts for a caller that holds nothing, which names nobody
	///  &mdash; the passkey names the member. Only the {@link PasskeyResponse#ticket} and
	///  {@link PasskeyResponse#response} are read. Read only where {@link #deviceCode} and
	///  {@link #totpCode} are empty; a contact's passkey signs nobody in here.
	PasskeyResponse? passkey;

	/// Creates a PairRequest.
	PairRequest({
			this.secret = "", 
			this.deviceName = "", 
			this.userName = "", 
			this.invitation = "", 
			this.deviceCode = "", 
			this.totpCode = "", 
			this.passkey, 
	});

	/// Parses a PairRequest from a string source.
	static PairRequest? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a PairRequest instance from the given reader.
	static PairRequest read(JsonReader json) {
		PairRequest result = PairRequest();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "PairRequest";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "secret": {
				secret = json.expectString();
				break;
			}
			case "deviceName": {
				deviceName = json.expectString();
				break;
			}
			case "userName": {
				userName = json.expectString();
				break;
			}
			case "invitation": {
				invitation = json.expectString();
				break;
			}
			case "deviceCode": {
				deviceCode = json.expectString();
				break;
			}
			case "totpCode": {
				totpCode = json.expectString();
				break;
			}
			case "passkey": {
				passkey = json.tryNull() ? null : PasskeyResponse.read(json);
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("secret");
		json.addString(secret);

		json.addKey("deviceName");
		json.addString(deviceName);

		json.addKey("userName");
		json.addString(userName);

		json.addKey("invitation");
		json.addString(invitation);

		json.addKey("deviceCode");
		json.addString(deviceCode);

		json.addKey("totpCode");
		json.addString(totpCode);

		var _passkey = passkey;
		if (_passkey != null) {
			json.addKey("passkey");
			_passkey.writeContent(json);
		}
	}

}

///  Answer to a successful {@link PairRequest}.
class PairResponse extends _JsonObject {
	///  The token to send as <code>Authorization: Bearer &lt;token&gt;</code> from now on.
	String token;

	///  The name the token was stored under.
	String deviceName;

	///  The name of the user this device now belongs to, empty while the owner is unnamed.
	String userName;

	///  The role of the signed-in user: <code>admin</code>, <code>member</code> or <code>guest</code>.
	String role;

	///  The folder below the server's base folder the user's library is rooted at, empty for the base folder itself.
	String space;

	/// Creates a PairResponse.
	PairResponse({
			this.token = "", 
			this.deviceName = "", 
			this.userName = "", 
			this.role = "", 
			this.space = "", 
	});

	/// Parses a PairResponse from a string source.
	static PairResponse? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a PairResponse instance from the given reader.
	static PairResponse read(JsonReader json) {
		PairResponse result = PairResponse();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "PairResponse";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "token": {
				token = json.expectString();
				break;
			}
			case "deviceName": {
				deviceName = json.expectString();
				break;
			}
			case "userName": {
				userName = json.expectString();
				break;
			}
			case "role": {
				role = json.expectString();
				break;
			}
			case "space": {
				space = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("token");
		json.addString(token);

		json.addKey("deviceName");
		json.addString(deviceName);

		json.addKey("userName");
		json.addString(userName);

		json.addKey("role");
		json.addString(role);

		json.addKey("space");
		json.addString(space);
	}

}

///  The authentication state of the caller, answered by <code>&lt;data&gt;/?type=auth</code>.
class AuthInfo extends _JsonObject {
	///  The authentication mode of the server: <code>off</code>, <code>writes</code>, or <code>all</code>.
	String mode;

	///  The name of the device the caller is paired as, empty if the caller is anonymous.
	String deviceName;

	///  Whether the caller may perform write requests.
	bool writeAllowed;

	///  The name of the signed-in user, empty for an anonymous caller or an owner without a name yet.
	String userName;

	///  The caller's role: <code>admin</code>, <code>member</code> or <code>guest</code>; empty for an anonymous caller.
	String role;

	///  The space the caller is in: the folder below the server's base folder their requests are
	///  resolved against, empty for the base folder itself.
	/// 
	///  <p>
	///  On a multi-space server (issue #82) this is the space of the address the request was sent to
	///  — the first segment of <code>&lt;context&gt;/&lt;space&gt;/data/...</code> — and every user,
	///  device and album the answer speaks of belongs to it. On a single-space server it is empty,
	///  as it was for a library that was never migrated.
	///  </p>
	String space;

	///  Which privacy levels the caller may see: <code>public</code>, <code>nonPrivate</code> or
	///  <code>all</code>; empty for an anonymous caller (issue #82).
	/// 
	///  <p>
	///  One of the two axes of the permission model of Phase 6, stored with the user and enforced by
	///  issue #83. It is compared against an image's privacy level, which does not change.
	///  </p>
	String clearance;

	///  Whether the caller may create share links, see issue #82; false for an anonymous caller.
	bool mayShare;

	///  How a position is shown on a map in this space, see issue #112.
	/// 
	///  <p>
	///  A URL template carrying <code>{lat}</code> and <code>{lon}</code>, which the app substitutes
	///  with the decimal degrees of an {@link ImagePart#getLocation() image's position} — a dot as
	///  the decimal separator, whatever the locale of the device. The default is
	///  <code>https://www.google.com/maps?q={lat},{lon}</code>; OpenStreetMap, Apple Maps or a map
	///  of one's own are simply other templates, which is why there is no provider to choose from.
	///  </p>
	/// 
	///  <p>
	///  A property of the <em>space</em>, read from its <code>.valbum/space.json</code> beside the
	///  name and the anonymous access, and answered here because <code>?type=auth</code> is the one
	///  request the app makes anyway. An older server answers nothing, and the app then applies the
	///  same default itself.
	///  </p>
	String mapUrl;

	///  Whether this space has the face index switched on, see issue #124.
	/// 
	///  <p>
	///  A property of the <em>space</em>, read from its <code>.valbum/space.json</code>
	///  (<code>faces: off|on</code>, missing means off) and answered here because
	///  <code>?type=auth</code> is the one request the application makes anyway. Processing the
	///  biometrics of one's family is the administrator's decision, so nothing is detected and nothing
	///  is offered until they made it. <code>false</code> also where the space asked for it but the
	///  machine cannot load the detector at all.
	///  </p>
	bool faces;

	///  Whether this space has its content search switched on, see issue #257 (<code>space.json</code>
	///  <code>content: on</code>): the app offers "More like this" on a photograph only then. Whether
	///  the embedder can answer right now is not said here, and "More like this" needs none.
	bool content;

	///  The share link this caller opened, <code>null</code> for everybody else (issue #51).
	/// 
	///  <p>
	///  Its presence is what tells the app that it is a session inside one shared subtree: the
	///  link's target is the root of the tree, there is no edit mode and no settings prompt, and
	///  {@link #writeAllowed} says whether the link allows contributions.
	///  </p>
	ShareInfo? share;

	///  The invitation this caller presented, <code>null</code> for everybody else (issue #52).
	/// 
	///  <p>
	///  An invitation token is no login: the caller is anonymous on every other endpoint, and this
	///  is the one place the server says what the invitation offers, so that the app can name the
	///  inviter and the role before it asks for a user name. An invitation that expired, was used or
	///  was withdrawn is answered <code>410 Gone</code> here instead.
	///  </p>
	InvitationInfo? invitation;

	///  The ways this server can prove the address of a recipient of a personal link, answered to a
	///  signed-in member only (issue #211); empty for everybody else.
	/// 
	///  <p>
	///  The same entries <code>IdentifyRequired.methods</code> carries: <code>mail-code</code> where
	///  the server can mail a code (issue #199) and <code>oidc:&lt;provider&gt;</code> with its label
	///  per provider of OpenID Connect (issue #200). The share dialog offers a link that is proven
	///  by an address &mdash; an open personal link, the group link &mdash; only where this is not
	///  empty.
	///  </p>
	List<ProofMethod> proofMethods;

	///  Where the inbox of this space is, see issue #226: the path of its folder relative to the data
	///  root of the space (<code>Inbox</code> by default, what <code>space.json</code>
	///  <code>inbox</code> names), so that the app never guesses and never chooses one.
	/// 
	///  <p>
	///  Answered to a signed-in member who may contribute to it (or edit it), and to everybody under
	///  <code>--auth off</code>; empty for a share link, an anonymous caller and a member who may only
	///  look. The folder need not exist yet: it is created by the first upload into it.
	///  </p>
	String inbox;

	///  How many photographs wait in the {@link #inbox}, see issue #226: the badge on the start page's
	///  inbox icon.
	/// 
	///  <p>
	///  The photographs the caller would see there — all of them for an editor, their own
	///  contributions for a member who may only contribute (issue #135) — without those rated as trash
	///  (−2), which the inbox screen hides. <code>0</code> wherever {@link #inbox} is empty.
	///  </p>
	int inboxCount;

	///  The ways a member signs a new browser in besides a code (issue #233), answered to everybody,
	///  signed in or not, so that the sign-in form offers exactly these: <code>totp</code> (name or
	///  e-mail address and a code of the authenticator app), <code>passkey</code> (only with a public
	///  address), <code>mail-code</code> (where the server can mail a code) and
	///  <code>oidc:&lt;provider&gt;</code> per provider of OpenID Connect.
	List<ProofMethod> signInMethods;

	///  Whether the caller presented a contact's own overview link (issue #267) and is recognised as
	///  that contact: the app leaves the link for the overview, <code>&lt;app base&gt;/shared/</code>.
	bool overview;

	/// Creates a AuthInfo.
	AuthInfo({
			this.mode = "", 
			this.deviceName = "", 
			this.writeAllowed = false, 
			this.userName = "", 
			this.role = "", 
			this.space = "", 
			this.clearance = "", 
			this.mayShare = false, 
			this.mapUrl = "", 
			this.faces = false, 
			this.content = false, 
			this.share, 
			this.invitation, 
			this.proofMethods = const [], 
			this.inbox = "", 
			this.inboxCount = 0, 
			this.signInMethods = const [], 
			this.overview = false, 
	});

	/// Parses a AuthInfo from a string source.
	static AuthInfo? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a AuthInfo instance from the given reader.
	static AuthInfo read(JsonReader json) {
		AuthInfo result = AuthInfo();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "AuthInfo";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "mode": {
				mode = json.expectString();
				break;
			}
			case "deviceName": {
				deviceName = json.expectString();
				break;
			}
			case "writeAllowed": {
				writeAllowed = json.expectBool();
				break;
			}
			case "userName": {
				userName = json.expectString();
				break;
			}
			case "role": {
				role = json.expectString();
				break;
			}
			case "space": {
				space = json.expectString();
				break;
			}
			case "clearance": {
				clearance = json.expectString();
				break;
			}
			case "mayShare": {
				mayShare = json.expectBool();
				break;
			}
			case "mapUrl": {
				mapUrl = json.expectString();
				break;
			}
			case "faces": {
				faces = json.expectBool();
				break;
			}
			case "content": {
				content = json.expectBool();
				break;
			}
			case "share": {
				share = json.tryNull() ? null : ShareInfo.read(json);
				break;
			}
			case "invitation": {
				invitation = json.tryNull() ? null : InvitationInfo.read(json);
				break;
			}
			case "proofMethods": {
				json.expectArray();
				proofMethods = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = ProofMethod.read(json);
						if (value != null) {
							proofMethods.add(value);
						}
					}
				}
				break;
			}
			case "inbox": {
				inbox = json.expectString();
				break;
			}
			case "inboxCount": {
				inboxCount = json.expectInt();
				break;
			}
			case "signInMethods": {
				json.expectArray();
				signInMethods = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = ProofMethod.read(json);
						if (value != null) {
							signInMethods.add(value);
						}
					}
				}
				break;
			}
			case "overview": {
				overview = json.expectBool();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("mode");
		json.addString(mode);

		json.addKey("deviceName");
		json.addString(deviceName);

		json.addKey("writeAllowed");
		json.addBool(writeAllowed);

		json.addKey("userName");
		json.addString(userName);

		json.addKey("role");
		json.addString(role);

		json.addKey("space");
		json.addString(space);

		json.addKey("clearance");
		json.addString(clearance);

		json.addKey("mayShare");
		json.addBool(mayShare);

		json.addKey("mapUrl");
		json.addString(mapUrl);

		json.addKey("faces");
		json.addBool(faces);

		json.addKey("content");
		json.addBool(content);

		var _share = share;
		if (_share != null) {
			json.addKey("share");
			_share.writeContent(json);
		}

		var _invitation = invitation;
		if (_invitation != null) {
			json.addKey("invitation");
			_invitation.writeContent(json);
		}

		json.addKey("proofMethods");
		json.startArray();
		for (var _element in proofMethods) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("inbox");
		json.addString(inbox);

		json.addKey("inboxCount");
		json.addNumber(inboxCount);

		json.addKey("signInMethods");
		json.startArray();
		for (var _element in signInMethods) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("overview");
		json.addBool(overview);
	}

}

///  The share link the caller opened, see {@link AuthInfo#share} and issue #51.
/// 
///  <p>
///  What the app needs to confine itself and to name what it shows; the token itself is never
///  answered, and neither are the link's privacy and rating limits — those are applied on the
///  server, on the way out.
///  </p>
class ShareInfo extends _JsonObject {
	///  Retired, always empty: the label of a link is private to its maker and never told to its
	///  visitors (the owner's list of links, <code>?type=shares</code>, still carries it).
	String label;

	///  When the link expires, an ISO-8601 instant; empty if it never does.
	String expires;

	///  What the link allows: <code>view</code>, <code>download</code>, <code>contribute</code>.
	List<RightName> rights;

	///  The canonical <code>~&lt;owner&gt;/&lt;path&gt;</code> of the link's target, so the app can name it.
	String path;

	///  Whether the link is anonymous or personal, see {@link ShareType} and issue #198.
	ShareType type;

	///  The contact this session is, <code>null</code> for an anonymous link (issue #198).
	/// 
	///  <p>
	///  Set exactly where a personal link was opened with a contact credential that it admits: who
	///  the server takes the caller to be, and therefore whom it attributes their uploads to. The
	///  app names them ("Not you?") and nothing more is said about the contact.
	///  </p>
	ContactInfo? contact;

	///  The ways the contact of this session may prove a further address, see issue #199.
	/// 
	///  <p>
	///  Answered beside {@link #contact} only: <code>mail-code</code> where the server can mail a
	///  code, so that the app offers "Add your e-mail so we recognise you on other devices", and
	///  <code>oidc:&lt;provider&gt;</code> per provider of OpenID Connect (issue #200); empty where
	///  there is neither, and for every caller who is no contact.
	///  </p>
	List<ProofMethod> methods;

	///  Whether the contact of this session has an e-mail address saved in the space, proven or not
	///  (issue #211); <code>false</code> for every caller who is no contact.
	/// 
	///  <p>
	///  The app offers "Add your e-mail so we recognise you on other devices" only where this is
	///  <code>false</code>. Nothing is said about the address itself, and nothing about anybody else.
	///  </p>
	bool contactHasEmail;

	///  On how many other browsers the contact of this session is signed in, see issue #203;
	///  <code>0</code> for every caller who is no contact.
	/// 
	///  <p>
	///  The live contact credentials of the contact besides the one this request came with. The app
	///  offers "Also signed in on n other browsers &mdash; sign out others" where it is not
	///  <code>0</code>, which <code>&lt;data&gt;/?action=end-other-sessions</code> does.
	///  </p>
	int otherSessions;

	///  How the contact of this session may be recognised on another browser besides their link
	///  (issues #208, #204); <code>null</code> for every caller who is no contact.
	ContactSignIns? signIns;

	/// Creates a ShareInfo.
	ShareInfo({
			this.label = "", 
			this.expires = "", 
			this.rights = const [], 
			this.path = "", 
			this.type = ShareType.anonymous, 
			this.contact, 
			this.methods = const [], 
			this.contactHasEmail = false, 
			this.otherSessions = 0, 
			this.signIns, 
	});

	/// Parses a ShareInfo from a string source.
	static ShareInfo? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a ShareInfo instance from the given reader.
	static ShareInfo read(JsonReader json) {
		ShareInfo result = ShareInfo();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "ShareInfo";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "label": {
				label = json.expectString();
				break;
			}
			case "expires": {
				expires = json.expectString();
				break;
			}
			case "rights": {
				json.expectArray();
				rights = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = RightName.read(json);
						if (value != null) {
							rights.add(value);
						}
					}
				}
				break;
			}
			case "path": {
				path = json.expectString();
				break;
			}
			case "type": {
				type = readShareType(json);
				break;
			}
			case "contact": {
				contact = json.tryNull() ? null : ContactInfo.read(json);
				break;
			}
			case "methods": {
				json.expectArray();
				methods = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = ProofMethod.read(json);
						if (value != null) {
							methods.add(value);
						}
					}
				}
				break;
			}
			case "contactHasEmail": {
				contactHasEmail = json.expectBool();
				break;
			}
			case "otherSessions": {
				otherSessions = json.expectInt();
				break;
			}
			case "signIns": {
				signIns = json.tryNull() ? null : ContactSignIns.read(json);
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("label");
		json.addString(label);

		json.addKey("expires");
		json.addString(expires);

		json.addKey("rights");
		json.startArray();
		for (var _element in rights) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("path");
		json.addString(path);

		json.addKey("type");
		writeShareType(json, type);

		var _contact = contact;
		if (_contact != null) {
			json.addKey("contact");
			_contact.writeContent(json);
		}

		json.addKey("methods");
		json.startArray();
		for (var _element in methods) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("contactHasEmail");
		json.addBool(contactHasEmail);

		json.addKey("otherSessions");
		json.addNumber(otherSessions);

		var _signIns = signIns;
		if (_signIns != null) {
			json.addKey("signIns");
			_signIns.writeContent(json);
		}
	}

}

///  The ways a contact is recognised on another browser besides their link, as the contact sees
///  them: an authenticator app (issue #208) and passkeys (issue #204). Since issue #233 the same for
///  a member, who signs a new browser in with them ({@link DeviceList#signIns}); the requests that
///  change them serve both, and pick the holder from the caller.
/// 
///  <p>
///  Answered in {@link ShareInfo#signIns} and by the requests that change them
///  (<code>?action=totp-confirm</code>, <code>?action=remove-sign-in</code>). Neither is ever the
///  default way in: the identification card offers each only to a contact who set it up.
///  </p>
class ContactSignIns extends _JsonObject {
	///  Since when an authenticator app signs the contact in, an ISO-8601 instant; empty while none does.
	String authenticator;

	///  The contact's passkeys (issue #204).
	List<ContactPasskey> passkeys;

	///  Whether the server offers passkeys at all: only with a public address
	///  (<code>VALBUM_PUBLIC_URL</code>), whose host is the relying party (issue #204).
	bool passkeysOffered;

	///  A member's proven e-mail addresses (issue #233): each signs them in through a mailed code or a
	///  provider of OpenID Connect, on the sign-in form and on any link. Added by a proof
	///  (<code>?action=prove-email</code>/<code>verify-email</code>, <code>oidc-start</code>), removed by
	///  <code>?action=remove-sign-in</code> with the method <code>email</code> and the address as id.
	///  Empty for a contact, whose addresses the contact's own requests answer.
	List<ContactAddress> addresses;

	/// Creates a ContactSignIns.
	ContactSignIns({
			this.authenticator = "", 
			this.passkeys = const [], 
			this.passkeysOffered = false, 
			this.addresses = const [], 
	});

	/// Parses a ContactSignIns from a string source.
	static ContactSignIns? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a ContactSignIns instance from the given reader.
	static ContactSignIns read(JsonReader json) {
		ContactSignIns result = ContactSignIns();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "ContactSignIns";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "authenticator": {
				authenticator = json.expectString();
				break;
			}
			case "passkeys": {
				json.expectArray();
				passkeys = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = ContactPasskey.read(json);
						if (value != null) {
							passkeys.add(value);
						}
					}
				}
				break;
			}
			case "passkeysOffered": {
				passkeysOffered = json.expectBool();
				break;
			}
			case "addresses": {
				json.expectArray();
				addresses = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = ContactAddress.read(json);
						if (value != null) {
							addresses.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("authenticator");
		json.addString(authenticator);

		json.addKey("passkeys");
		json.startArray();
		for (var _element in passkeys) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("passkeysOffered");
		json.addBool(passkeysOffered);

		json.addKey("addresses");
		json.startArray();
		for (var _element in addresses) {
			_element.writeContent(json);
		}
		json.endArray();
	}

}

///  A passkey ceremony was started (issue #204): the answer of
///  <code>&lt;data&gt;/?action=passkey-register-start</code> (a contact in their session registers a
///  passkey) and of <code>&lt;data&gt;/?action=passkey-start</code> (a visitor not recognised yet
///  signs in with one).
class PasskeyOptions extends _JsonObject {
	///  What the answer names: single use, for a few minutes, in this space and for this caller.
	String ticket;

	///  The options for <code>navigator.credentials.create</code> or <code>.get</code> in their JSON
	///  form (WebAuthn Level 3, binary values base64url), a string the page decodes.
	String options;

	///  Until when the answer is taken, an ISO-8601 instant.
	String expires;

	/// Creates a PasskeyOptions.
	PasskeyOptions({
			this.ticket = "", 
			this.options = "", 
			this.expires = "", 
	});

	/// Parses a PasskeyOptions from a string source.
	static PasskeyOptions? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a PasskeyOptions instance from the given reader.
	static PasskeyOptions read(JsonReader json) {
		PasskeyOptions result = PasskeyOptions();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "PasskeyOptions";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "ticket": {
				ticket = json.expectString();
				break;
			}
			case "options": {
				options = json.expectString();
				break;
			}
			case "expires": {
				expires = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("ticket");
		json.addString(ticket);

		json.addKey("options");
		json.addString(options);

		json.addKey("expires");
		json.addString(expires);
	}

}

///  The browser's answer to a passkey ceremony (issue #204):
///  <code>&lt;data&gt;/?action=passkey-register</code> stores the passkey and answers the contact's
///  {@link ContactSignIns}; <code>&lt;data&gt;/?action=passkey-verify</code> signs a visitor in and
///  answers a {@link ContactCredential}.
class PasskeyResponse extends _JsonObject {
	///  The {@link PasskeyOptions#ticket} of the ceremony.
	String ticket;

	///  What <code>navigator.credentials</code> answered, in the JSON form of a
	///  <code>PublicKeyCredential</code> (binary values base64url).
	String response;

	///  Whether to remember this browser: 90 days renewed on use, else 24 hours (sign-in only).
	bool remember;

	///  The name the contact wants to be greeted by; empty keeps what they had (sign-in only).
	String displayName;

	///  The name of this browser as a member's device, where the proof names a member and signs them
	///  in (issue #233, see {@link ContactCredential#member}); empty for "Unnamed device".
	String deviceName;

	/// Creates a PasskeyResponse.
	PasskeyResponse({
			this.ticket = "", 
			this.response = "", 
			this.remember = false, 
			this.displayName = "", 
			this.deviceName = "", 
	});

	/// Parses a PasskeyResponse from a string source.
	static PasskeyResponse? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a PasskeyResponse instance from the given reader.
	static PasskeyResponse read(JsonReader json) {
		PasskeyResponse result = PasskeyResponse();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "PasskeyResponse";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "ticket": {
				ticket = json.expectString();
				break;
			}
			case "response": {
				response = json.expectString();
				break;
			}
			case "remember": {
				remember = json.expectBool();
				break;
			}
			case "displayName": {
				displayName = json.expectString();
				break;
			}
			case "deviceName": {
				deviceName = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("ticket");
		json.addString(ticket);

		json.addKey("response");
		json.addString(response);

		json.addKey("remember");
		json.addBool(remember);

		json.addKey("displayName");
		json.addString(displayName);

		json.addKey("deviceName");
		json.addString(deviceName);
	}

}

///  The contact a session of a personal link is, see {@link ShareInfo#contact} and issue #198.
class ContactInfo extends _JsonObject {
	///  The id of the contact in the space's register.
	String id;

	///  The name to greet the contact by: their own display name, else the name the space gives them.
	/// 
	///  <p>
	///  The space's name is what the sharer wrote into the address field the link was sent with, so
	///  it is no secret to the recipient; the contact's own name replaces it once they gave one.
	///  </p>
	String displayName;

	/// Creates a ContactInfo.
	ContactInfo({
			this.id = "", 
			this.displayName = "", 
	});

	/// Parses a ContactInfo from a string source.
	static ContactInfo? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a ContactInfo instance from the given reader.
	static ContactInfo read(JsonReader json) {
		ContactInfo result = ContactInfo();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "ContactInfo";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "id": {
				id = json.expectString();
				break;
			}
			case "displayName": {
				displayName = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("id");
		json.addString(id);

		json.addKey("displayName");
		json.addString(displayName);
	}

}

///  Everything shared with a contact in this space, the answer of <code>&lt;data&gt;/?type=shared</code>,
///  see issue #267.
/// 
///  <p>
///  Asked by the overview at <code>&lt;app base&gt;/shared/</code> with the contact credential alone
///  (<code>X-VAlbum-Contact</code>, beside <code>X-VAlbum-Shared: all</code> and no bearer). One
///  {@link SharedAlbum} per link the contact may open: a personal link addressed to them, and an open
///  personal link they opened &mdash; neither expired, deleted nor shut to them. Rights are never
///  merged: two links on the same or nested folders are two albums.
///  </p>
class SharedWithYou extends _JsonObject {
	///  Who the server takes the caller to be.
	ContactInfo? contact;

	///  The albums, the most recently shared first.
	List<SharedAlbum> albums;

	///  On how many other browsers the contact is signed in, see {@link ShareInfo#otherSessions}.
	int otherSessions;

	///  How the contact may be recognised on another browser, see {@link ShareInfo#signIns}.
	ContactSignIns? signIns;

	/// Creates a SharedWithYou.
	SharedWithYou({
			this.contact, 
			this.albums = const [], 
			this.otherSessions = 0, 
			this.signIns, 
	});

	/// Parses a SharedWithYou from a string source.
	static SharedWithYou? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a SharedWithYou instance from the given reader.
	static SharedWithYou read(JsonReader json) {
		SharedWithYou result = SharedWithYou();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "SharedWithYou";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "contact": {
				contact = json.tryNull() ? null : ContactInfo.read(json);
				break;
			}
			case "albums": {
				json.expectArray();
				albums = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = SharedAlbum.read(json);
						if (value != null) {
							albums.add(value);
						}
					}
				}
				break;
			}
			case "otherSessions": {
				otherSessions = json.expectInt();
				break;
			}
			case "signIns": {
				signIns = json.tryNull() ? null : ContactSignIns.read(json);
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		var _contact = contact;
		if (_contact != null) {
			json.addKey("contact");
			_contact.writeContent(json);
		}

		json.addKey("albums");
		json.startArray();
		for (var _element in albums) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("otherSessions");
		json.addNumber(otherSessions);

		var _signIns = signIns;
		if (_signIns != null) {
			json.addKey("signIns");
			_signIns.writeContent(json);
		}
	}

}

///  One link of {@link SharedWithYou}: what the link itself shows of its folder, see issue #267.
/// 
///  <p>
///  Never a token: the link is opened through the contact credential, at
///  <code>&lt;app base&gt;/shared/&lt;link&gt;/</code>, whose requests carry
///  <code>X-VAlbum-Shared: &lt;link&gt;</code> beside the credential, and everything below is exactly
///  that link's view.
///  </p>
class SharedAlbum extends _JsonObject {
	///  The id of the link.
	String link;

	///  The shared folder's tile as the link itself sees it: its title, and its picture as filtered
	///  for the link (privacy, rating floor, label), whose {@link ThumbnailInfo#image} is relative to
	///  the shared folder, the root of the link's view; <code>null</code> where the folder is gone.
	FolderInfo? folder;

	///  The member who shared it.
	String sharedBy;

	///  When the link expires, an ISO-8601 instant; empty if it never does.
	String expires;

	///  What the link allows: <code>view</code>, <code>download</code>, <code>contribute</code>.
	List<RightName> rights;

	///  When the link was shared, an ISO-8601 instant.
	String created;

	/// Creates a SharedAlbum.
	SharedAlbum({
			this.link = "", 
			this.folder, 
			this.sharedBy = "", 
			this.expires = "", 
			this.rights = const [], 
			this.created = "", 
	});

	/// Parses a SharedAlbum from a string source.
	static SharedAlbum? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a SharedAlbum instance from the given reader.
	static SharedAlbum read(JsonReader json) {
		SharedAlbum result = SharedAlbum();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "SharedAlbum";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "link": {
				link = json.expectString();
				break;
			}
			case "folder": {
				folder = json.tryNull() ? null : FolderInfo.read(json);
				break;
			}
			case "sharedBy": {
				sharedBy = json.expectString();
				break;
			}
			case "expires": {
				expires = json.expectString();
				break;
			}
			case "rights": {
				json.expectArray();
				rights = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = RightName.read(json);
						if (value != null) {
							rights.add(value);
						}
					}
				}
				break;
			}
			case "created": {
				created = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("link");
		json.addString(link);

		var _folder = folder;
		if (_folder != null) {
			json.addKey("folder");
			_folder.writeContent(json);
		}

		json.addKey("sharedBy");
		json.addString(sharedBy);

		json.addKey("expires");
		json.addString(expires);

		json.addKey("rights");
		json.startArray();
		for (var _element in rights) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("created");
		json.addString(created);
	}

}

///  Request asking a folder which of the given contents it already holds, sent to
///  <code>&lt;folder&gt;/?action=check</code>.
/// 
///  <p>
///  Asking is a read: it only reveals what the folder contains. A client sends it before an upload
///  so that it can skip transferring what is already there.
///  </p>
class UploadCheck extends _JsonObject {
	///  The contents the client intends to upload.
	/// 
	///  <p>
	///  A list of messages, not a list of plain strings: the Dart backend of the model generator
	///  mis-types a <code>repeated string</code> field.
	///  </p>
	List<ContentHash> hashes;

	/// Creates a UploadCheck.
	UploadCheck({
			this.hashes = const [], 
	});

	/// Parses a UploadCheck from a string source.
	static UploadCheck? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a UploadCheck instance from the given reader.
	static UploadCheck read(JsonReader json) {
		UploadCheck result = UploadCheck();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "UploadCheck";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "hashes": {
				json.expectArray();
				hashes = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = ContentHash.read(json);
						if (value != null) {
							hashes.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("hashes");
		json.startArray();
		for (var _element in hashes) {
			_element.writeContent(json);
		}
		json.endArray();
	}

}

///  The hash of a single content, see {@link UploadCheck}.
class ContentHash extends _JsonObject {
	///  The SHA-256 hash (lower-case hex) of the content.
	String hash;

	/// Creates a ContentHash.
	ContentHash({
			this.hash = "", 
	});

	/// Parses a ContentHash from a string source.
	static ContentHash? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a ContentHash instance from the given reader.
	static ContentHash read(JsonReader json) {
		ContentHash result = ContentHash();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "ContentHash";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "hash": {
				hash = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("hash");
		json.addString(hash);
	}

}

///  Answer to an {@link UploadCheck} naming those of the asked hashes the space already holds.
/// 
///  <p>
///  Since issue #118 the answer is not limited to the addressed folder any more: a photo that was
///  synced into the inbox and then moved into an album is still <em>present</em>, wherever it went,
///  see {@link PresentFile#name}. A contribution through a share link is the exception and stays
///  confined to the shared folder: a link sees no more of the space than its folder.
///  </p>
class UploadCheckResult extends _JsonObject {
	///  The asked contents that are already present, in the order they were asked for.
	List<PresentFile> present;

	///  How far the space's hash index has got, see issue #118; <code>null</code> where the server
	///  keeps no index (an older build, or a share-link caller, which is answered from the shared
	///  folder alone).
	/// 
	///  <p>
	///  A client that syncs a camera roll reads it before it transfers anything: while the index is
	///  incomplete, a photo that lies in a not-yet-indexed album is not recognised and would be
	///  uploaded a second time.
	///  </p>
	IndexProgress? indexed;

	///  The asked contents the space does not hold because somebody deleted them from it, see issue
	///  #352; never one of {@link #present}.
	/// 
	///  <p>
	///  A client that syncs a camera roll leaves them alone. An upload somebody asks for by hand sends
	///  them all the same, and the server takes them. A share-link caller is told none.
	///  </p>
	List<ContentHash> deleted;

	/// Creates a UploadCheckResult.
	UploadCheckResult({
			this.present = const [], 
			this.indexed, 
			this.deleted = const [], 
	});

	/// Parses a UploadCheckResult from a string source.
	static UploadCheckResult? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a UploadCheckResult instance from the given reader.
	static UploadCheckResult read(JsonReader json) {
		UploadCheckResult result = UploadCheckResult();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "UploadCheckResult";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "present": {
				json.expectArray();
				present = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = PresentFile.read(json);
						if (value != null) {
							present.add(value);
						}
					}
				}
				break;
			}
			case "indexed": {
				indexed = json.tryNull() ? null : IndexProgress.read(json);
				break;
			}
			case "deleted": {
				json.expectArray();
				deleted = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = ContentHash.read(json);
						if (value != null) {
							deleted.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("present");
		json.startArray();
		for (var _element in present) {
			_element.writeContent(json);
		}
		json.endArray();

		var _indexed = indexed;
		if (_indexed != null) {
			json.addKey("indexed");
			_indexed.writeContent(json);
		}

		json.addKey("deleted");
		json.startArray();
		for (var _element in deleted) {
			_element.writeContent(json);
		}
		json.endArray();
	}

}

///  How far the hash index of a space has got, see {@link UploadCheckResult#indexed} and issue #118.
/// 
///  <p>
///  Folders, not photos: the index walks the space one folder at a time, and a folder is the unit a
///  person recognises in a progress line. {@link #done} equals {@link #total} exactly when the index
///  is complete; while the index has not even said how much there is to do, {@link #total} is one
///  more than {@link #done}, so that an incomplete index never reads as a complete one.
///  </p>
class IndexProgress extends _JsonObject {
	///  The number of folders that are indexed.
	int done;

	///  The number of folders holding images; never less than {@link #done}.
	int total;

	/// Creates a IndexProgress.
	IndexProgress({
			this.done = 0, 
			this.total = 0, 
	});

	/// Parses a IndexProgress from a string source.
	static IndexProgress? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a IndexProgress instance from the given reader.
	static IndexProgress read(JsonReader json) {
		IndexProgress result = IndexProgress();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "IndexProgress";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "done": {
				done = json.expectInt();
				break;
			}
			case "total": {
				total = json.expectInt();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("done");
		json.addNumber(done);

		json.addKey("total");
		json.addNumber(total);
	}

}

///  How far the server has got bringing the albums of a space up to date in the background, see
///  issue #236: <code>&lt;data&gt;/?type=catch-up</code>, answered to an administrator of the space
///  only.
/// 
///  <p>
///  Read-only and derived from what the server is doing at the moment it is asked; nothing of it is
///  stored. Counted since the server started: a restart walks the library again, quickly where
///  everything is done already.
///  </p>
class CatchUpStatus extends _JsonObject {
	///  How many albums had their photo steps run (previews, cover, faces, places).
	int albumsDone;

	///  How many albums the background knows of: every folder holding photos or videos.
	int albumsTotal;

	///  The step running now, {@link CatchUpStep#IDLE} while nothing runs.
	CatchUpStep step;

	///  The folder the step runs on, relative to the root of the space; empty while idle.
	String folder;

	///  How many videos still wait for their teaser or playback rendition.
	int videosRemaining;

	///  How many photos and videos still wait to be described for the content search of issue #257,
	///  queued or waiting for the embedder; <code>0</code> where the space has it off.
	int contentRemaining;

	///  What failed last, as the server words it ("previews: IMG_1.jpg: &lt;reason&gt;"); empty while
	///  nothing failed. A failure is retried when its folder changes, never in a loop.
	String failure;

	///  Where {@link #failure} happened, relative to the root of the space.
	String failureFolder;

	///  Whether the background waits because requests are being served (they always go first).
	bool yielding;

	///  Whether the space has the content search of issue #257 on; every <code>content*</code> field
	///  below is empty where it is off.
	bool contentEnabled;

	///  How many photos and videos of the space are described for the content search, of
	///  {@link #contentTotal}: what the step found in the cache of every album it looked at, kept up as
	///  it describes. Whether their work happens to be queued plays no part.
	int contentDescribed;

	///  How many photos and videos of the space are to be described for the content search: every one
	///  with a preview in an album the background looked at since the start.
	int contentTotal;

	///  Why the content search cannot describe photos now, as the server words it (no embedder, the
	///  embedder unreachable, still preparing or downloading its model, refusing the key...); empty while
	///  it can. The albums whose photos wait for it are counted in {@link #contentRemaining}.
	String contentWaiting;

	///  When the embedder is asked again, in milliseconds since the epoch; <code>0</code> while
	///  {@link #contentWaiting} is empty.
	int contentRetryAt;

	/// Creates a CatchUpStatus.
	CatchUpStatus({
			this.albumsDone = 0, 
			this.albumsTotal = 0, 
			this.step = CatchUpStep.idle, 
			this.folder = "", 
			this.videosRemaining = 0, 
			this.contentRemaining = 0, 
			this.failure = "", 
			this.failureFolder = "", 
			this.yielding = false, 
			this.contentEnabled = false, 
			this.contentDescribed = 0, 
			this.contentTotal = 0, 
			this.contentWaiting = "", 
			this.contentRetryAt = 0, 
	});

	/// Parses a CatchUpStatus from a string source.
	static CatchUpStatus? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a CatchUpStatus instance from the given reader.
	static CatchUpStatus read(JsonReader json) {
		CatchUpStatus result = CatchUpStatus();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "CatchUpStatus";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "albumsDone": {
				albumsDone = json.expectInt();
				break;
			}
			case "albumsTotal": {
				albumsTotal = json.expectInt();
				break;
			}
			case "step": {
				step = readCatchUpStep(json);
				break;
			}
			case "folder": {
				folder = json.expectString();
				break;
			}
			case "videosRemaining": {
				videosRemaining = json.expectInt();
				break;
			}
			case "contentRemaining": {
				contentRemaining = json.expectInt();
				break;
			}
			case "failure": {
				failure = json.expectString();
				break;
			}
			case "failureFolder": {
				failureFolder = json.expectString();
				break;
			}
			case "yielding": {
				yielding = json.expectBool();
				break;
			}
			case "contentEnabled": {
				contentEnabled = json.expectBool();
				break;
			}
			case "contentDescribed": {
				contentDescribed = json.expectInt();
				break;
			}
			case "contentTotal": {
				contentTotal = json.expectInt();
				break;
			}
			case "contentWaiting": {
				contentWaiting = json.expectString();
				break;
			}
			case "contentRetryAt": {
				contentRetryAt = json.expectInt();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("albumsDone");
		json.addNumber(albumsDone);

		json.addKey("albumsTotal");
		json.addNumber(albumsTotal);

		json.addKey("step");
		writeCatchUpStep(json, step);

		json.addKey("folder");
		json.addString(folder);

		json.addKey("videosRemaining");
		json.addNumber(videosRemaining);

		json.addKey("contentRemaining");
		json.addNumber(contentRemaining);

		json.addKey("failure");
		json.addString(failure);

		json.addKey("failureFolder");
		json.addString(failureFolder);

		json.addKey("yielding");
		json.addBool(yielding);

		json.addKey("contentEnabled");
		json.addBool(contentEnabled);

		json.addKey("contentDescribed");
		json.addNumber(contentDescribed);

		json.addKey("contentTotal");
		json.addNumber(contentTotal);

		json.addKey("contentWaiting");
		json.addString(contentWaiting);

		json.addKey("contentRetryAt");
		json.addNumber(contentRetryAt);
	}

}

///  A step of the background work, see {@link CatchUpStatus#step}.
enum CatchUpStep {
	///  Nothing runs; the first constant, and what a client that does not know a value reads.
	idle,
	///  The content hashes of a folder's photos, see issue #235.
	hash,
	///  The previews of an album's photos, and the display renditions of HEIC and raw pictures.
	previews,
	///  The picture of an album's tile, and of the tiles of the folders above it.
	cover,
	///  Looking for faces, where the space has them on.
	faces,
	///  Where the photos were taken, see issue #234.
	places,
	///  The teaser or the playback rendition of a video.
	videos,
	///  A step this description does not name.
	other,
	///  Finding out what the files of a folder are: which photographs and videos it holds, their
	///  sizes and dates, and which cannot be read, see issue #253. An album is answered from what
	///  this step recorded.
	analysis,
	///  Describing photos for the content search, where the space has it on, see issue #257.
	content,
}

/// Writes a value of CatchUpStep to a JSON stream.
void writeCatchUpStep(JsonSink json, CatchUpStep value) {
	switch (value) {
		case CatchUpStep.idle: json.addString("IDLE"); break;
		case CatchUpStep.hash: json.addString("HASH"); break;
		case CatchUpStep.previews: json.addString("PREVIEWS"); break;
		case CatchUpStep.cover: json.addString("COVER"); break;
		case CatchUpStep.faces: json.addString("FACES"); break;
		case CatchUpStep.places: json.addString("PLACES"); break;
		case CatchUpStep.videos: json.addString("VIDEOS"); break;
		case CatchUpStep.other: json.addString("OTHER"); break;
		case CatchUpStep.analysis: json.addString("ANALYSIS"); break;
		case CatchUpStep.content: json.addString("CONTENT"); break;
		default: throw ("No such literal: " + value.name);
	}
}

/// Reads a value of CatchUpStep from a JSON stream.
CatchUpStep readCatchUpStep(JsonReader json) {
	switch (json.expectString()) {
		case "IDLE": return CatchUpStep.idle;
		case "HASH": return CatchUpStep.hash;
		case "PREVIEWS": return CatchUpStep.previews;
		case "COVER": return CatchUpStep.cover;
		case "FACES": return CatchUpStep.faces;
		case "PLACES": return CatchUpStep.places;
		case "VIDEOS": return CatchUpStep.videos;
		case "OTHER": return CatchUpStep.other;
		case "ANALYSIS": return CatchUpStep.analysis;
		case "CONTENT": return CatchUpStep.content;
		default: return CatchUpStep.idle;
	}
}

///  Everything the server of a space is doing, waiting for and failing at, for the status page of
///  issue #305: <code>&lt;data&gt;/?type=status</code>.
/// 
///  <p>
///  Derived from what the server is doing at the moment it is asked; only the "seen" marks of the
///  {@link StatusProblem problems} are stored (in the index of the space, shared by its
///  administrators). Answered to every member, and refused to a share link and an anonymous caller:
///  a member who is no administrator gets {@link #admin} <code>false</code> and nothing else, because
///  what fails names albums and files the member may not be allowed to see, and the paths on the
///  server are the administrator's business. Nothing secret is in it: no key, no token.
///  </p>
class StatusInfo extends _JsonObject {
	///  Whether the caller administers the space; every other field is empty where not.
	bool admin;

	///  The background work of the space, as <code>?type=catch-up</code> answers it.
	CatchUpStatus? catchUp;

	///  How many albums each photo step of the background is done with, in the order the steps run;
	///  counted since the server started, of {@link CatchUpStatus#albumsTotal}.
	List<StatusStep> steps;

	///  How far the index of the photos' contents (their hashes, which the duplicates and the
	///  camera-roll sync wait for) has got.
	IndexProgress? index;

	///  The files of place names being downloaded or waiting for their download, by name.
	List<StatusKey> placesLoading;

	///  Every problem of the server, merged by cause: the background's failures, the folders the server
	///  cannot write, the embedder that does not answer, faces or videos this machine cannot make, a
	///  download of place names that failed. A problem is gone when it is fixed.
	List<StatusProblem> problems;

	///  The folder of the space on the server, absolute: where the paths of the problems are below.
	String root;

	/// Creates a StatusInfo.
	StatusInfo({
			this.admin = false, 
			this.catchUp, 
			this.steps = const [], 
			this.index, 
			this.placesLoading = const [], 
			this.problems = const [], 
			this.root = "", 
	});

	/// Parses a StatusInfo from a string source.
	static StatusInfo? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a StatusInfo instance from the given reader.
	static StatusInfo read(JsonReader json) {
		StatusInfo result = StatusInfo();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "StatusInfo";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "admin": {
				admin = json.expectBool();
				break;
			}
			case "catchUp": {
				catchUp = json.tryNull() ? null : CatchUpStatus.read(json);
				break;
			}
			case "steps": {
				json.expectArray();
				steps = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = StatusStep.read(json);
						if (value != null) {
							steps.add(value);
						}
					}
				}
				break;
			}
			case "index": {
				index = json.tryNull() ? null : IndexProgress.read(json);
				break;
			}
			case "placesLoading": {
				json.expectArray();
				placesLoading = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = StatusKey.read(json);
						if (value != null) {
							placesLoading.add(value);
						}
					}
				}
				break;
			}
			case "problems": {
				json.expectArray();
				problems = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = StatusProblem.read(json);
						if (value != null) {
							problems.add(value);
						}
					}
				}
				break;
			}
			case "root": {
				root = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("admin");
		json.addBool(admin);

		var _catchUp = catchUp;
		if (_catchUp != null) {
			json.addKey("catchUp");
			_catchUp.writeContent(json);
		}

		json.addKey("steps");
		json.startArray();
		for (var _element in steps) {
			_element.writeContent(json);
		}
		json.endArray();

		var _index = index;
		if (_index != null) {
			json.addKey("index");
			_index.writeContent(json);
		}

		json.addKey("placesLoading");
		json.startArray();
		for (var _element in placesLoading) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("problems");
		json.startArray();
		for (var _element in problems) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("root");
		json.addString(root);
	}

}

///  How far one step of the background has got, see {@link StatusInfo#steps}.
class StatusStep extends _JsonObject {
	///  The step, {@link CatchUpStep#OTHER} for one this description does not name.
	CatchUpStep step;

	///  The step's own name, as the server's log says it.
	String name;

	///  How many albums the step is done with.
	int done;

	///  How many albums there are.
	int total;

	/// Creates a StatusStep.
	StatusStep({
			this.step = CatchUpStep.idle, 
			this.name = "", 
			this.done = 0, 
			this.total = 0, 
	});

	/// Parses a StatusStep from a string source.
	static StatusStep? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a StatusStep instance from the given reader.
	static StatusStep read(JsonReader json) {
		StatusStep result = StatusStep();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "StatusStep";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "step": {
				step = readCatchUpStep(json);
				break;
			}
			case "name": {
				name = json.expectString();
				break;
			}
			case "done": {
				done = json.expectInt();
				break;
			}
			case "total": {
				total = json.expectInt();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("step");
		writeCatchUpStep(json, step);

		json.addKey("name");
		json.addString(name);

		json.addKey("done");
		json.addNumber(done);

		json.addKey("total");
		json.addNumber(total);
	}

}

///  What a {@link StatusProblem} is about.
enum StatusProblemKind {
	///  A step of the background failed on files or folders; the first constant, also for a kind a client does not know.
	failure,
	///  Folders the server's user cannot write: nothing generated can be stored beside their photos.
	unwritable,
	///  The embedder of the content search does not answer, see issue #257.
	embedder,
	///  The space asked for faces, and this machine cannot detect them.
	faces,
	///  This machine cannot make the renditions of videos.
	videos,
	///  A file of place names could not be downloaded, see issue #234.
	places,
}

/// Writes a value of StatusProblemKind to a JSON stream.
void writeStatusProblemKind(JsonSink json, StatusProblemKind value) {
	switch (value) {
		case StatusProblemKind.failure: json.addString("FAILURE"); break;
		case StatusProblemKind.unwritable: json.addString("UNWRITABLE"); break;
		case StatusProblemKind.embedder: json.addString("EMBEDDER"); break;
		case StatusProblemKind.faces: json.addString("FACES"); break;
		case StatusProblemKind.videos: json.addString("VIDEOS"); break;
		case StatusProblemKind.places: json.addString("PLACES"); break;
		default: throw ("No such literal: " + value.name);
	}
}

/// Reads a value of StatusProblemKind from a JSON stream.
StatusProblemKind readStatusProblemKind(JsonReader json) {
	switch (json.expectString()) {
		case "FAILURE": return StatusProblemKind.failure;
		case "UNWRITABLE": return StatusProblemKind.unwritable;
		case "EMBEDDER": return StatusProblemKind.embedder;
		case "FACES": return StatusProblemKind.faces;
		case "VIDEOS": return StatusProblemKind.videos;
		case "PLACES": return StatusProblemKind.places;
		default: return StatusProblemKind.failure;
	}
}

///  One problem of the server, see {@link StatusInfo#problems}: one cause, with every file or folder
///  it concerns.
class StatusProblem extends _JsonObject {
	///  What identifies the cause: the kind, the step and the reason. The same while the cause is the
	///  same, so that the app can mark it as seen.
	String id;

	///  What the problem is about.
	StatusProblemKind kind;

	///  The step that failed, for {@link StatusProblemKind#FAILURE}.
	CatchUpStep step;

	///  The step's own name, for {@link StatusProblemKind#FAILURE}.
	String stepName;

	///  Why, as the server words it.
	String reason;

	///  How many files (or folders, where the cause is a folder's) it concerns: {@link #items}.
	int files;

	///  In how many albums.
	int albums;

	///  Every file or folder it concerns, by folder and name; for {@link StatusProblemKind#UNWRITABLE}
	///  every folder with its path on the server and how many photos it holds.
	List<StatusItem> items;

	///  Whether an administrator marked the problem as seen, and it did not change since: no new file,
	///  no other reason.
	bool seen;

	///  Whether <code>?action=status-retry</code> can do something for it now.
	bool retryable;

	///  When it is tried again by itself, in milliseconds since the epoch; <code>0</code> for not by itself.
	int retryAt;

	/// Creates a StatusProblem.
	StatusProblem({
			this.id = "", 
			this.kind = StatusProblemKind.failure, 
			this.step = CatchUpStep.idle, 
			this.stepName = "", 
			this.reason = "", 
			this.files = 0, 
			this.albums = 0, 
			this.items = const [], 
			this.seen = false, 
			this.retryable = false, 
			this.retryAt = 0, 
	});

	/// Parses a StatusProblem from a string source.
	static StatusProblem? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a StatusProblem instance from the given reader.
	static StatusProblem read(JsonReader json) {
		StatusProblem result = StatusProblem();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "StatusProblem";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "id": {
				id = json.expectString();
				break;
			}
			case "kind": {
				kind = readStatusProblemKind(json);
				break;
			}
			case "step": {
				step = readCatchUpStep(json);
				break;
			}
			case "stepName": {
				stepName = json.expectString();
				break;
			}
			case "reason": {
				reason = json.expectString();
				break;
			}
			case "files": {
				files = json.expectInt();
				break;
			}
			case "albums": {
				albums = json.expectInt();
				break;
			}
			case "items": {
				json.expectArray();
				items = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = StatusItem.read(json);
						if (value != null) {
							items.add(value);
						}
					}
				}
				break;
			}
			case "seen": {
				seen = json.expectBool();
				break;
			}
			case "retryable": {
				retryable = json.expectBool();
				break;
			}
			case "retryAt": {
				retryAt = json.expectInt();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("id");
		json.addString(id);

		json.addKey("kind");
		writeStatusProblemKind(json, kind);

		json.addKey("step");
		writeCatchUpStep(json, step);

		json.addKey("stepName");
		json.addString(stepName);

		json.addKey("reason");
		json.addString(reason);

		json.addKey("files");
		json.addNumber(files);

		json.addKey("albums");
		json.addNumber(albums);

		json.addKey("items");
		json.startArray();
		for (var _element in items) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("seen");
		json.addBool(seen);

		json.addKey("retryable");
		json.addBool(retryable);

		json.addKey("retryAt");
		json.addNumber(retryAt);
	}

}

///  One file or folder of a {@link StatusProblem}.
class StatusItem extends _JsonObject {
	///  The folder, relative to the root of the space; empty for the root.
	String folder;

	///  The file (or video) in it, empty where the problem is the folder's.
	String name;

	///  The folder's path on the server, absolute, for {@link StatusProblemKind#UNWRITABLE}.
	String path;

	///  How many photos and videos the folder holds, for {@link StatusProblemKind#UNWRITABLE}.
	int photos;

	///  What could not be stored there, for {@link StatusProblemKind#UNWRITABLE}.
	String what;

	/// Creates a StatusItem.
	StatusItem({
			this.folder = "", 
			this.name = "", 
			this.path = "", 
			this.photos = 0, 
			this.what = "", 
	});

	/// Parses a StatusItem from a string source.
	static StatusItem? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a StatusItem instance from the given reader.
	static StatusItem read(JsonReader json) {
		StatusItem result = StatusItem();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "StatusItem";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "folder": {
				folder = json.expectString();
				break;
			}
			case "name": {
				name = json.expectString();
				break;
			}
			case "path": {
				path = json.expectString();
				break;
			}
			case "photos": {
				photos = json.expectInt();
				break;
			}
			case "what": {
				what = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("folder");
		json.addString(folder);

		json.addKey("name");
		json.addString(name);

		json.addKey("path");
		json.addString(path);

		json.addKey("photos");
		json.addNumber(photos);

		json.addKey("what");
		json.addString(what);
	}

}

///  A name or an id in a list, see {@link StatusInfo#placesLoading} and {@link StatusSeen#ids}.
class StatusKey extends _JsonObject {
	///  The name or id.
	String id;

	/// Creates a StatusKey.
	StatusKey({
			this.id = "", 
	});

	/// Parses a StatusKey from a string source.
	static StatusKey? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a StatusKey instance from the given reader.
	static StatusKey read(JsonReader json) {
		StatusKey result = StatusKey();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "StatusKey";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "id": {
				id = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("id");
		json.addString(id);
	}

}

///  Marks problems of the status as seen, <code>POST &lt;data&gt;/?action=status-seen</code>, see
///  {@link StatusProblem#seen}; answered with the {@link StatusInfo} as it is then. An
///  administrator's write.
class StatusSeen extends _JsonObject {
	///  The {@link StatusProblem#id ids} of the problems marked.
	List<StatusKey> ids;

	///  Whether every problem is marked ("Mark all as seen").
	bool all;

	/// Creates a StatusSeen.
	StatusSeen({
			this.ids = const [], 
			this.all = false, 
	});

	/// Parses a StatusSeen from a string source.
	static StatusSeen? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a StatusSeen instance from the given reader.
	static StatusSeen read(JsonReader json) {
		StatusSeen result = StatusSeen();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "StatusSeen";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "ids": {
				json.expectArray();
				ids = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = StatusKey.read(json);
						if (value != null) {
							ids.add(value);
						}
					}
				}
				break;
			}
			case "all": {
				all = json.expectBool();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("ids");
		json.startArray();
		for (var _element in ids) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("all");
		json.addBool(all);
	}

}

///  Tries again what a problem of the status failed at, now, <code>POST &lt;data&gt;/?action=status-retry</code>:
///  for a cause fixed elsewhere (the embedder started, the permissions mended). Answered with the
///  {@link StatusInfo} as it is then; a problem that is fixed leaves the list once the retry is done.
///  An administrator's write.
class StatusRetry extends _JsonObject {
	///  The {@link StatusProblem#id} of the problem.
	String id;

	/// Creates a StatusRetry.
	StatusRetry({
			this.id = "", 
	});

	/// Parses a StatusRetry from a string source.
	static StatusRetry? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a StatusRetry instance from the given reader.
	static StatusRetry read(JsonReader json) {
		StatusRetry result = StatusRetry();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "StatusRetry";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "id": {
				id = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("id");
		json.addString(id);
	}

}

///  The photographs of a space that lie in more than one album, see issue #220 and
///  <code>&lt;data&gt;/?type=duplicates</code>.
/// 
///  <p>
///  Read-only: nothing is moved or deleted by asking. Every copy is one the caller may see, exactly
///  as the album itself would show it to them; a content of which the caller sees fewer than two
///  copies is no group for them.
///  </p>
class DuplicateList extends _JsonObject {
	///  The groups, the most copies first, then the newest photograph, then by the path of the first
	///  copy.
	List<DuplicateGroup> groups;

	///  How far the space's hash index has got, see issue #118: while it is incomplete, a copy in a
	///  folder not indexed yet is simply not known, and the list is what is known so far.
	IndexProgress? indexed;

	/// Creates a DuplicateList.
	DuplicateList({
			this.groups = const [], 
			this.indexed, 
	});

	/// Parses a DuplicateList from a string source.
	static DuplicateList? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a DuplicateList instance from the given reader.
	static DuplicateList read(JsonReader json) {
		DuplicateList result = DuplicateList();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "DuplicateList";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "groups": {
				json.expectArray();
				groups = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = DuplicateGroup.read(json);
						if (value != null) {
							groups.add(value);
						}
					}
				}
				break;
			}
			case "indexed": {
				indexed = json.tryNull() ? null : IndexProgress.read(json);
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("groups");
		json.startArray();
		for (var _element in groups) {
			_element.writeContent(json);
		}
		json.endArray();

		var _indexed = indexed;
		if (_indexed != null) {
			json.addKey("indexed");
			_indexed.writeContent(json);
		}
	}

}

///  One photograph of a {@link DuplicateList}, with every album it lies in.
class DuplicateGroup extends _JsonObject {
	///  The SHA-256 hash (lower-case hex) of the content the group was found by; a stable key, and
	///  nothing to address. Of a raw photograph standing beside its JPEG (issue #191) one of the two.
	String hash;

	///  The date of the photograph (of its first copy), milliseconds since the epoch, 0 if unknown.
	int date;

	///  Every visible copy, at least two, in different albums; the first one stands for the group.
	List<DuplicateCopy> copies;

	///  The photograph of the first copy, as much as its thumbnail needs: name, kind, date, size,
	///  orientation and crop &mdash; nothing else of the album's description.
	ImagePart? image;

	/// Creates a DuplicateGroup.
	DuplicateGroup({
			this.hash = "", 
			this.date = 0, 
			this.copies = const [], 
			this.image, 
	});

	/// Parses a DuplicateGroup from a string source.
	static DuplicateGroup? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a DuplicateGroup instance from the given reader.
	static DuplicateGroup read(JsonReader json) {
		DuplicateGroup result = DuplicateGroup();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "DuplicateGroup";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "hash": {
				hash = json.expectString();
				break;
			}
			case "date": {
				date = json.expectInt();
				break;
			}
			case "copies": {
				json.expectArray();
				copies = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = DuplicateCopy.read(json);
						if (value != null) {
							copies.add(value);
						}
					}
				}
				break;
			}
			case "image": {
				image = json.tryNull() ? null : ImagePart.read(json);
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("hash");
		json.addString(hash);

		json.addKey("date");
		json.addNumber(date);

		json.addKey("copies");
		json.startArray();
		for (var _element in copies) {
			_element.writeContent(json);
		}
		json.endArray();

		var _image = image;
		if (_image != null) {
			json.addKey("image");
			_image.writeContent(json);
		}
	}

}

///  One copy of a {@link DuplicateGroup}: a photograph of one album.
class DuplicateCopy extends _JsonObject {
	///  The album's path relative to the root of the caller's space, segments separated by
	///  <code>/</code>; the empty string for the root itself.
	String album;

	///  The album's title, empty where it has none (the app then shows the folder name).
	String title;

	///  The album's {@link AlbumInfo#effectiveDate}, 0 where it has none.
	int albumDate;

	///  The name of the photograph in the album, the name it is addressed and opened by: of a raw
	///  standing beside its JPEG (issue #191) the JPEG's, because the two are one photograph.
	String name;

	/// Creates a DuplicateCopy.
	DuplicateCopy({
			this.album = "", 
			this.title = "", 
			this.albumDate = 0, 
			this.name = "", 
	});

	/// Parses a DuplicateCopy from a string source.
	static DuplicateCopy? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a DuplicateCopy instance from the given reader.
	static DuplicateCopy read(JsonReader json) {
		DuplicateCopy result = DuplicateCopy();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "DuplicateCopy";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "album": {
				album = json.expectString();
				break;
			}
			case "title": {
				title = json.expectString();
				break;
			}
			case "albumDate": {
				albumDate = json.expectInt();
				break;
			}
			case "name": {
				name = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("album");
		json.addString(album);

		json.addKey("title");
		json.addString(title);

		json.addKey("albumDate");
		json.addNumber(albumDate);

		json.addKey("name");
		json.addString(name);
	}

}

///  Photographs of the same scenery in several albums of a space, see issue #257 and
///  <code>&lt;data&gt;/?type=similar</code>: the overview beside the {@link DuplicateList} of #220.
/// 
///  <p>
///  Three levels of "the same" are kept apart: the same content (a {@link DuplicateList}), the same
///  recording with other metadata (<code>SameRecording</code>, #167) and a similar picture, which
///  this is. Read-only and derived from the vectors of the content search: two photographs are
///  linked where the cosine of their pictures' vectors is at least the scenery threshold
///  (<code>ContentSearch#SCENERY_THRESHOLD</code>), among the nearest each has in the space, and a
///  group is what is linked. Two copies of one content are never linked to each other: they are a
///  duplicate, not a similar shot. Every photograph is one the caller may see, exactly as its album
///  would show it to them; a group of which the caller sees fewer than two contents, or photographs
///  in fewer than two albums, is no group for them.
///  </p>
class SimilarList extends _JsonObject {
	///  The groups, the most photographs first, then the newest, then by the path of the first.
	List<SimilarGroup> groups;

	///  How many of the photographs the caller may see have been described for the content search
	///  ({@link IndexProgress#done}) of how many there are ({@link IndexProgress#total}): while some
	///  are not, a photograph not described yet is in no group, and the list is what is known so far.
	IndexProgress? described;

	///  Whether the space has the content search switched on; where it is off there are no vectors to
	///  compare, and the list is empty.
	bool content;

	/// Creates a SimilarList.
	SimilarList({
			this.groups = const [], 
			this.described, 
			this.content = false, 
	});

	/// Parses a SimilarList from a string source.
	static SimilarList? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a SimilarList instance from the given reader.
	static SimilarList read(JsonReader json) {
		SimilarList result = SimilarList();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "SimilarList";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "groups": {
				json.expectArray();
				groups = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = SimilarGroup.read(json);
						if (value != null) {
							groups.add(value);
						}
					}
				}
				break;
			}
			case "described": {
				described = json.tryNull() ? null : IndexProgress.read(json);
				break;
			}
			case "content": {
				content = json.expectBool();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("groups");
		json.startArray();
		for (var _element in groups) {
			_element.writeContent(json);
		}
		json.endArray();

		var _described = described;
		if (_described != null) {
			json.addKey("described");
			_described.writeContent(json);
		}

		json.addKey("content");
		json.addBool(content);
	}

}

///  Photographs of a {@link SimilarList} that look alike, in at least two albums.
class SimilarGroup extends _JsonObject {
	///  The date of the first photograph, milliseconds since the epoch, 0 if unknown.
	int date;

	///  The photographs, at least two, by their album's date, then its path, then their name.
	List<SimilarPhoto> photos;

	/// Creates a SimilarGroup.
	SimilarGroup({
			this.date = 0, 
			this.photos = const [], 
	});

	/// Parses a SimilarGroup from a string source.
	static SimilarGroup? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a SimilarGroup instance from the given reader.
	static SimilarGroup read(JsonReader json) {
		SimilarGroup result = SimilarGroup();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "SimilarGroup";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "date": {
				date = json.expectInt();
				break;
			}
			case "photos": {
				json.expectArray();
				photos = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = SimilarPhoto.read(json);
						if (value != null) {
							photos.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("date");
		json.addNumber(date);

		json.addKey("photos");
		json.startArray();
		for (var _element in photos) {
			_element.writeContent(json);
		}
		json.endArray();
	}

}

///  One photograph of a {@link SimilarGroup}.
class SimilarPhoto extends _JsonObject {
	///  The album's path relative to the root of the caller's space, segments separated by
	///  <code>/</code>; the empty string for the root itself.
	String album;

	///  The album's title, empty where it has none (the app then shows the folder name).
	String title;

	///  The album's {@link AlbumInfo#effectiveDate}, 0 where it has none.
	int albumDate;

	///  The name of the photograph in the album, the name it is addressed and opened by.
	String name;

	///  The photograph, as much as its thumbnail needs: name, kind, date, size, orientation, crop and
	///  poster &mdash; nothing else of the album's description.
	ImagePart? image;

	/// Creates a SimilarPhoto.
	SimilarPhoto({
			this.album = "", 
			this.title = "", 
			this.albumDate = 0, 
			this.name = "", 
			this.image, 
	});

	/// Parses a SimilarPhoto from a string source.
	static SimilarPhoto? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a SimilarPhoto instance from the given reader.
	static SimilarPhoto read(JsonReader json) {
		SimilarPhoto result = SimilarPhoto();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "SimilarPhoto";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "album": {
				album = json.expectString();
				break;
			}
			case "title": {
				title = json.expectString();
				break;
			}
			case "albumDate": {
				albumDate = json.expectInt();
				break;
			}
			case "name": {
				name = json.expectString();
				break;
			}
			case "image": {
				image = json.tryNull() ? null : ImagePart.read(json);
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("album");
		json.addString(album);

		json.addKey("title");
		json.addString(title);

		json.addKey("albumDate");
		json.addNumber(albumDate);

		json.addKey("name");
		json.addString(name);

		var _image = image;
		if (_image != null) {
			json.addKey("image");
			_image.writeContent(json);
		}
	}

}

///  A content of an {@link UploadCheckResult} that the space already holds.
class PresentFile extends _JsonObject {
	///  The SHA-256 hash (lower-case hex) that was asked for.
	String hash;

	///  Where the content is, relative to the root of the caller's space.
	/// 
	///  <p>
	///  A bare file name when the addressed folder itself holds the content, exactly as before issue
	///  #118; a path with <code>/</code> as separator (<code>2020/Trip/IMG_1.jpg</code>) when it
	///  lies elsewhere in the space. The client only shows it — nothing is addressed by it.
	///  </p>
	String name;

	/// Creates a PresentFile.
	PresentFile({
			this.hash = "", 
			this.name = "", 
	});

	/// Parses a PresentFile from a string source.
	static PresentFile? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a PresentFile instance from the given reader.
	static PresentFile read(JsonReader json) {
		PresentFile result = PresentFile();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "PresentFile";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "hash": {
				hash = json.expectString();
				break;
			}
			case "name": {
				name = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("hash");
		json.addString(hash);

		json.addKey("name");
		json.addString(name);
	}

}

///  Answer to an upload, telling for every received file whether it was stored or was already
///  present.
/// 
///  <p>
///  An upload is idempotent: a retry after a lost connection reports the files as
///  {@link UploadedFile#getStatus() present} instead of storing them a second time.
///  </p>
class UploadResult extends _JsonObject {
	///  One entry per stored or present file of the upload request, in the order they were received.
	List<UploadedFile> files;

	///  The files of the request that were not taken, in the order they were received, see issue
	///  #186.
	/// 
	///  <p>
	///  A file of a format the library does not hold (a <code>.bmp</code>, a <code>.txt</code>) or
	///  of a name it never shows (a hidden name, a NAS's or a desktop's litter) is refused on its
	///  own: every other file of the request is stored as if it had come alone. Empty where
	///  everything was taken; a request that holds nothing the library takes is refused as a whole
	///  (<code>415</code> with an {@link ErrorInfo} naming the files) instead.
	///  </p>
	List<RefusedFile> refused;

	/// Creates a UploadResult.
	UploadResult({
			this.files = const [], 
			this.refused = const [], 
	});

	/// Parses a UploadResult from a string source.
	static UploadResult? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a UploadResult instance from the given reader.
	static UploadResult read(JsonReader json) {
		UploadResult result = UploadResult();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "UploadResult";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "files": {
				json.expectArray();
				files = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = UploadedFile.read(json);
						if (value != null) {
							files.add(value);
						}
					}
				}
				break;
			}
			case "refused": {
				json.expectArray();
				refused = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = RefusedFile.read(json);
						if (value != null) {
							refused.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("files");
		json.startArray();
		for (var _element in files) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("refused");
		json.startArray();
		for (var _element in refused) {
			_element.writeContent(json);
		}
		json.endArray();
	}

}

///  A file of an upload that was not stored, see {@link UploadResult#refused}.
class RefusedFile extends _JsonObject {
	///  The file name as it was sent by the client.
	String name;

	///  Why it was not stored, a sentence naming the file, meant for the user.
	String reason;

	/// Creates a RefusedFile.
	RefusedFile({
			this.name = "", 
			this.reason = "", 
	});

	/// Parses a RefusedFile from a string source.
	static RefusedFile? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a RefusedFile instance from the given reader.
	static RefusedFile read(JsonReader json) {
		RefusedFile result = RefusedFile();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "RefusedFile";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "name": {
				name = json.expectString();
				break;
			}
			case "reason": {
				reason = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("name");
		json.addString(name);

		json.addKey("reason");
		json.addString(reason);
	}

}

///  What happened to a single file of an upload, see {@link UploadResult}.
class UploadedFile extends _JsonObject {
	///  The file name as it was sent by the client.
	String name;

	///  The name of the file on the server: the (potentially de-duplicated) name the contents were
	///  stored under, or the name of the existing file that already had these contents.
	String storedAs;

	///  The SHA-256 hash (lower-case hex) of the received contents, as computed by the server.
	String hash;

	///  <code>stored</code> if the contents were written to the album, <code>present</code> if the
	///  folder already held them and nothing was written.
	String status;

	/// Creates a UploadedFile.
	UploadedFile({
			this.name = "", 
			this.storedAs = "", 
			this.hash = "", 
			this.status = "", 
	});

	/// Parses a UploadedFile from a string source.
	static UploadedFile? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a UploadedFile instance from the given reader.
	static UploadedFile read(JsonReader json) {
		UploadedFile result = UploadedFile();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "UploadedFile";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "name": {
				name = json.expectString();
				break;
			}
			case "storedAs": {
				storedAs = json.expectString();
				break;
			}
			case "hash": {
				hash = json.expectString();
				break;
			}
			case "status": {
				status = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("name");
		json.addString(name);

		json.addKey("storedAs");
		json.addString(storedAs);

		json.addKey("hash");
		json.addString(hash);

		json.addKey("status");
		json.addString(status);
	}

}

///  Request to move entries of one folder into another one, sent to
///  <code>&lt;source folder&gt;/?action=move</code>.
/// 
///  <p>
///  Moving is a rename: the pixels of an original are never touched, and everything the album knows
///  about a moved image (rating, privacy level, comment, orientation) travels with it, see issue
///  #47.
///  </p>
class MoveRequest extends _JsonObject {
	///  The folder the named entries are moved into, as a path relative to the caller's space.
	/// 
	///  <p>
	///  The empty string is the space root itself. A path leaving the caller's space is refused, as
	///  it is on every other endpoint.
	///  </p>
	String target;

	///  The entries of the addressed folder to move.
	/// 
	///  <p>
	///  Either the {@link ImagePart#name} of an image or video file, or the name of a sub-folder (an
	///  album or a folder of folders). Naming the representative of an {@link ImageGroup} moves the
	///  whole group; naming another member of it takes only that member out of the group.
	///  </p>
	/// 
	///  <p>
	///  A list of messages, not a list of plain strings: the Dart backend of the model generator
	///  mis-types a <code>repeated string</code> field, see {@link UploadCheck#hashes}.
	///  </p>
	List<MoveName> names;

	///  Present where the target was created for this very request, in the dialog the request was
	///  made from, see issues #273 and #277; absent for a target that existed before.
	/// 
	///  <p>
	///  The server cannot tell an album made a moment ago from one that has been there for years,
	///  and the two are covered differently: adding photographs never touches the cover of an album
	///  (or a collection) that existed before, whereas the one created for them is given its cover
	///  by what arrived, see {@link CreatedTarget}.
	///  </p>
	/// 
	///  <p>
	///  A message rather than a flag so that it is absent from a request that has none: a message
	///  field is written only where it is set, a plain field always. A move and a collect read it;
	///  the delete and zip requests that share this message never set it.
	///  </p>
	CreatedTarget? created;

	/// Creates a MoveRequest.
	MoveRequest({
			this.target = "", 
			this.names = const [], 
			this.created, 
	});

	/// Parses a MoveRequest from a string source.
	static MoveRequest? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a MoveRequest instance from the given reader.
	static MoveRequest read(JsonReader json) {
		MoveRequest result = MoveRequest();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "MoveRequest";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "target": {
				target = json.expectString();
				break;
			}
			case "names": {
				json.expectArray();
				names = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = MoveName.read(json);
						if (value != null) {
							names.add(value);
						}
					}
				}
				break;
			}
			case "created": {
				created = json.tryNull() ? null : CreatedTarget.read(json);
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("target");
		json.addString(target);

		json.addKey("names");
		json.startArray();
		for (var _element in names) {
			_element.writeContent(json);
		}
		json.endArray();

		var _created = created;
		if (_created != null) {
			json.addKey("created");
			_created.writeContent(json);
		}
	}

}

///  The target of a {@link MoveRequest} was created for it, see {@link MoveRequest#created}.
/// 
///  <p>
///  The target is then given its cover in the same step as the photographs arrive, under the names
///  they arrived with, and only where it has no cover yet: (1) the first best-rated photograph that
///  arrived where its rating is above normal; else (2) the photograph of {@link #cover}; else (3)
///  the first photograph that arrived in the order of their dates. A trashed or unreadable
///  photograph never counts. Where the hinted photograph was set aside because the target already
///  held the identical file, the copy that is there stands for it.
///  </p>
class CreatedTarget extends _JsonObject {
	///  The photograph the request was opened on (the context menu of a photo, see issue #273): one
	///  of {@link MoveRequest#names}, as it is named in the addressed folder; empty for none (the
	///  selection bar has no photograph under the pointer).
	String cover;

	/// Creates a CreatedTarget.
	CreatedTarget({
			this.cover = "", 
	});

	/// Parses a CreatedTarget from a string source.
	static CreatedTarget? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a CreatedTarget instance from the given reader.
	static CreatedTarget read(JsonReader json) {
		CreatedTarget result = CreatedTarget();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "CreatedTarget";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "cover": {
				cover = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("cover");
		json.addString(cover);
	}

}

///  The name of a single entry to move, see {@link MoveRequest#names}.
class MoveName extends _JsonObject {
	///  The name of the entry in the source folder.
	String name;

	/// Creates a MoveName.
	MoveName({
			this.name = "", 
	});

	/// Parses a MoveName from a string source.
	static MoveName? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a MoveName instance from the given reader.
	static MoveName read(JsonReader json) {
		MoveName result = MoveName();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "MoveName";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "name": {
				name = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("name");
		json.addString(name);
	}

}

///  Request to keep copies of a photograph as references to one of them, sent to the root of the
///  space as <code>?action=keep-as-references</code> (or <code>?action=keep-as-references-check</code>
///  for what it would do, with nothing done), see issue #307.
/// 
///  <p>
///  For a photograph that lies as identical files in several albums ({@link DuplicateGroup}): the
///  {@link #original} stays where it is, and every one of the {@link #copies} is replaced in its album
///  by a reference to the original, in the copy's place, with the copy's labels and, where it
///  differs from the original's, the copy's description as the reference's own. The copy's file goes
///  into the trash of its album (it is rated as trash there), from where the purge deletes it. The
///  answer is a {@link MoveResult} with one {@link MoveOutcome} per copy, named as asked: the name of
///  the reference in the copy's album, or why that copy was refused.
///  </p>
class KeepAsReferencesRequest extends _JsonObject {
	///  The photograph to keep as the original: the path of its file relative to the caller's space,
	///  <code>&lt;album&gt;/&lt;name&gt;</code> as a {@link DuplicateCopy} names it.
	String original;

	///  The copies to replace by references, each the path of its file like {@link #original}.
	List<MoveName> copies;

	/// Creates a KeepAsReferencesRequest.
	KeepAsReferencesRequest({
			this.original = "", 
			this.copies = const [], 
	});

	/// Parses a KeepAsReferencesRequest from a string source.
	static KeepAsReferencesRequest? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a KeepAsReferencesRequest instance from the given reader.
	static KeepAsReferencesRequest read(JsonReader json) {
		KeepAsReferencesRequest result = KeepAsReferencesRequest();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "KeepAsReferencesRequest";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "original": {
				original = json.expectString();
				break;
			}
			case "copies": {
				json.expectArray();
				copies = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = MoveName.read(json);
						if (value != null) {
							copies.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("original");
		json.addString(original);

		json.addKey("copies");
		json.startArray();
		for (var _element in copies) {
			_element.writeContent(json);
		}
		json.endArray();
	}

}

///  Answer to a {@link MoveRequest}: what happened to every name it asked for.
/// 
///  <p>
///  A refusal that concerns a single entry is reported here, not as an error: the other entries did
///  move. Only a request that could not be carried out at all (an unreadable body, a folder that
///  does not exist, a caller that may not write) is answered with an {@link ErrorInfo}.
///  </p>
class MoveResult extends _JsonObject {
	///  One entry per {@link MoveRequest#names}, in the order they were asked for.
	List<MoveOutcome> outcomes;

	/// Creates a MoveResult.
	MoveResult({
			this.outcomes = const [], 
	});

	/// Parses a MoveResult from a string source.
	static MoveResult? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a MoveResult instance from the given reader.
	static MoveResult read(JsonReader json) {
		MoveResult result = MoveResult();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "MoveResult";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "outcomes": {
				json.expectArray();
				outcomes = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = MoveOutcome.read(json);
						if (value != null) {
							outcomes.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("outcomes");
		json.startArray();
		for (var _element in outcomes) {
			_element.writeContent(json);
		}
		json.endArray();
	}

}

///  What happened to a single entry of a {@link MoveRequest}.
class MoveOutcome extends _JsonObject {
	///  The name as it was asked for in {@link MoveRequest#names}.
	String name;

	///  The name the entry has in the target folder now, empty if it was not moved.
	/// 
	///  <p>
	///  It differs from {@link #name} when the target folder already held that name with different
	///  contents: the moved file is renamed exactly as a colliding upload is. When the target
	///  already held the very same contents, this is the name of the file that has them there.
	///  </p>
	/// 
	///  <p>
	///  A folder that the target's {@link ListingInfo#placement} rule filed away reports the path it
	///  has below the target folder (<code>2020/2020 Trip</code>), not just its name, see issue #48.
	///  </p>
	String newName;

	///  Why the entry was not moved, or what happened to it besides being moved; empty when it moved
	///  plainly.
	/// 
	///  <p>
	///  Nothing declines silently: an entry that did not move always says why here.
	///  </p>
	String message;

	///  The photographs of this entry a delete moved into an album that references them instead of
	///  into the trash, see issue #307; empty for every other outcome.
	/// 
	///  <p>
	///  A photograph shown in other albums is never deleted into nothing: it goes to the album of its
	///  oldest reference and takes that reference's place there. For a photograph named by the
	///  request, at most one entry; for an album, one per such photograph below it.
	///  </p>
	List<KeptPhoto> kept;

	/// Creates a MoveOutcome.
	MoveOutcome({
			this.name = "", 
			this.newName = "", 
			this.message = "", 
			this.kept = const [], 
	});

	/// Parses a MoveOutcome from a string source.
	static MoveOutcome? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a MoveOutcome instance from the given reader.
	static MoveOutcome read(JsonReader json) {
		MoveOutcome result = MoveOutcome();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "MoveOutcome";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "name": {
				name = json.expectString();
				break;
			}
			case "newName": {
				newName = json.expectString();
				break;
			}
			case "message": {
				message = json.expectString();
				break;
			}
			case "kept": {
				json.expectArray();
				kept = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = KeptPhoto.read(json);
						if (value != null) {
							kept.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("name");
		json.addString(name);

		json.addKey("newName");
		json.addString(newName);

		json.addKey("message");
		json.addString(message);

		json.addKey("kept");
		json.startArray();
		for (var _element in kept) {
			_element.writeContent(json);
		}
		json.endArray();
	}

}

///  A photograph that a delete moved into an album referencing it instead of into the trash, see
///  issue #307 and {@link MoveOutcome#kept}.
class KeptPhoto extends _JsonObject {
	///  The photograph as it was named in the folder deleted from: its name, or its path below the
	///  deleted album (<code>2020 Trip/b.jpg</code>).
	String photo;

	///  The album it lies in now, in the coordinates of the request, like {@link CreateResult#path}.
	String album;

	///  The title of that album, its folder name where it has none.
	String title;

	///  The name the photograph has in that album now: the name of the reference it replaced.
	String name;

	/// Creates a KeptPhoto.
	KeptPhoto({
			this.photo = "", 
			this.album = "", 
			this.title = "", 
			this.name = "", 
	});

	/// Parses a KeptPhoto from a string source.
	static KeptPhoto? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a KeptPhoto instance from the given reader.
	static KeptPhoto read(JsonReader json) {
		KeptPhoto result = KeptPhoto();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "KeptPhoto";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "photo": {
				photo = json.expectString();
				break;
			}
			case "album": {
				album = json.expectString();
				break;
			}
			case "title": {
				title = json.expectString();
				break;
			}
			case "name": {
				name = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("photo");
		json.addString(photo);

		json.addKey("album");
		json.addString(album);

		json.addKey("title");
		json.addString(title);

		json.addKey("name");
		json.addString(name);
	}

}

///  Answer to a <code>PUT</code> that created a new album folder, telling where the album landed, see
///  issue #48.
/// 
///  <p>
///  The folder a client asks for is not necessarily the folder the album ends up in: when the folder
///  above it carries a {@link ListingInfo#placement} rule, the album is filed into its year (or
///  month) folder. A client that ignores this answer would look for its new album where it is not.
///  </p>
class CreateResult extends _JsonObject {
	///  The path of the created folder, relative to the caller's space; never empty.
	/// 
	///  <p>
	///  The same coordinates a {@link MoveRequest#target} is given in.
	///  </p>
	String path;

	///  Why the album is not where it was asked for; empty when it was created exactly there.
	/// 
	///  <p>
	///  Nothing happens silently: an album that was filed away by a rule says so here.
	///  </p>
	String message;

	///  The photographs this write rated as trash that are shown in other albums, and were moved into
	///  one of those instead, see issue #307 and {@link MoveOutcome#kept}.
	List<KeptPhoto> kept;

	/// Creates a CreateResult.
	CreateResult({
			this.path = "", 
			this.message = "", 
			this.kept = const [], 
	});

	/// Parses a CreateResult from a string source.
	static CreateResult? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a CreateResult instance from the given reader.
	static CreateResult read(JsonReader json) {
		CreateResult result = CreateResult();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "CreateResult";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "path": {
				path = json.expectString();
				break;
			}
			case "message": {
				message = json.expectString();
				break;
			}
			case "kept": {
				json.expectArray();
				kept = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = KeptPhoto.read(json);
						if (value != null) {
							kept.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("path");
		json.addString(path);

		json.addKey("message");
		json.addString(message);

		json.addKey("kept");
		json.startArray();
		for (var _element in kept) {
			_element.writeContent(json);
		}
		json.endArray();
	}

}

///  Answer to <code>&lt;folder&gt;/?action=refresh-cache</code>, see issue #98.
/// 
///  <p>
///  An administrator throws the generated files of one folder away — the thumbnails and the video
///  renditions the server made itself — and the server makes them anew the next time they are asked
///  for. Nothing else in the folder is touched, so the number below is the whole of what happened.
///  </p>
class CacheRefreshed extends _JsonObject {
	///  How many generated files were deleted; zero when the folder had no cache at all.
	/// 
	///  <p>
	///  Worth showing: it is the only evidence the caller gets that the broken thumbnail they were
	///  looking at is really gone.
	///  </p>
	int removed;

	/// Creates a CacheRefreshed.
	CacheRefreshed({
			this.removed = 0, 
	});

	/// Parses a CacheRefreshed from a string source.
	static CacheRefreshed? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a CacheRefreshed instance from the given reader.
	static CacheRefreshed read(JsonReader json) {
		CacheRefreshed result = CacheRefreshed();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "CacheRefreshed";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "removed": {
				removed = json.expectInt();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("removed");
		json.addNumber(removed);
	}

}

///  Answer to <code>&lt;folder&gt;/?action=reanalyze</code>, see issue #161.
/// 
///  <p>
///  A part a sidecar already lists is never analysed again (issue #78), so a library described
///  before the camera (#78) or the position (#112) existed carries neither. On request the server
///  reads the headers of every photograph and video below the folder once more &mdash; never a pixel
///  &mdash; and fills in what the sidecar lacks: an empty {@link ImagePart#getCamera() camera} and an
///  absent (or <code>0/0</code>) {@link ImagePart#getLocation() location}. Nothing that is stored is
///  ever changed, least of all a date the author corrected &mdash; with one exception, see
///  <code>datesCorrected</code>.
///  </p>
/// 
///  <p>
///  An album is re-read while the request waits. A folder of folders is re-read one album after the
///  other on a low-priority thread of the space; the request waits a few seconds for it and, where
///  that is not enough, is answered <code>202</code> with the counts so far and {@link #running} set.
///  The same counts are read back with <code>GET &lt;folder&gt;/?type=reanalyze</code>, and asking
///  for the same folder again while it runs joins that run instead of starting a second one.
///  </p>
class ReanalyzeResult extends _JsonObject {
	///  How many photographs and videos were looked at.
	int examined;

	///  How many of them gained a camera, a position or both.
	int filled;

	///  How many album sidecars were written; an album that gained nothing is not written.
	int albums;

	///  Whether the run goes on in the background, so the counts are the counts so far.
	bool running;

	///  How many photographs had their recording time corrected (issue #183).
	/// 
	///  <p>
	///  Before issue #183 the wall clock of a photograph without an EXIF offset was read as UTC. A
	///  stored {@link ImagePart#getDate() date} is corrected only where it equals, to the
	///  millisecond, what that reading makes of the file, the file carries no offset, and the reading
	///  of today (the GPS time, else the zone of the space) differs: a date the author corrected
	///  never matches and stays. The album's order is left as stored.
	///  </p>
	int datesCorrected;

	/// Creates a ReanalyzeResult.
	ReanalyzeResult({
			this.examined = 0, 
			this.filled = 0, 
			this.albums = 0, 
			this.running = false, 
			this.datesCorrected = 0, 
	});

	/// Parses a ReanalyzeResult from a string source.
	static ReanalyzeResult? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a ReanalyzeResult instance from the given reader.
	static ReanalyzeResult read(JsonReader json) {
		ReanalyzeResult result = ReanalyzeResult();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "ReanalyzeResult";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "examined": {
				examined = json.expectInt();
				break;
			}
			case "filled": {
				filled = json.expectInt();
				break;
			}
			case "albums": {
				albums = json.expectInt();
				break;
			}
			case "running": {
				running = json.expectBool();
				break;
			}
			case "datesCorrected": {
				datesCorrected = json.expectInt();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("examined");
		json.addNumber(examined);

		json.addKey("filled");
		json.addNumber(filled);

		json.addKey("albums");
		json.addNumber(albums);

		json.addKey("running");
		json.addBool(running);

		json.addKey("datesCorrected");
		json.addNumber(datesCorrected);
	}

}

///  A sharing grant: who may do what on which subtree, see issue #49.
/// 
///  <p>
///  The one sharing mechanism of this server. A grant is identified by its {@link #owner}, its
///  {@link #path} and its {@link #subject}; granting again replaces the {@link #rights}, revoking
///  removes it. Grants are inherited downwards: a grant on a folder covers everything below it.
///  </p>
/// 
///  <p>
///  Sent to <code>&lt;folder&gt;/?action=grant</code> and <code>&lt;folder&gt;/?action=revoke</code>,
///  where the {@link #owner} and the {@link #path} are taken from the URL and whatever the body says
///  about them is ignored.
///  </p>
class Grant extends _JsonObject {
	///  The name of the user in whose space the granted subtree lies.
	String owner;

	///  The granted folder, as a path relative to the owner's space; the empty string is the whole
	///  space.
	String path;

	///  Who is granted: <code>user:&lt;name&gt;</code>, <code>group:&lt;name&gt;</code>,
	///  <code>anonymous</code> (everybody, signed in or not), or <code>token:&lt;id&gt;</code> (a
	///  share link, issue #51).
	String subject;

	///  What is granted: <code>view</code>, <code>download</code>, <code>contribute</code>,
	///  <code>edit</code>.
	/// 
	///  <p>
	///  A list of messages, not a list of plain strings, see {@link FolderResource#rights}.
	///  </p>
	List<RightName> rights;

	///  When the grant was made, an ISO-8601 instant; answered by the server, ignored in a request.
	String created;

	/// Creates a Grant.
	Grant({
			this.owner = "", 
			this.path = "", 
			this.subject = "", 
			this.rights = const [], 
			this.created = "", 
	});

	/// Parses a Grant from a string source.
	static Grant? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a Grant instance from the given reader.
	static Grant read(JsonReader json) {
		Grant result = Grant();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "Grant";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "owner": {
				owner = json.expectString();
				break;
			}
			case "path": {
				path = json.expectString();
				break;
			}
			case "subject": {
				subject = json.expectString();
				break;
			}
			case "rights": {
				json.expectArray();
				rights = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = RightName.read(json);
						if (value != null) {
							rights.add(value);
						}
					}
				}
				break;
			}
			case "created": {
				created = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("owner");
		json.addString(owner);

		json.addKey("path");
		json.addString(path);

		json.addKey("subject");
		json.addString(subject);

		json.addKey("rights");
		json.startArray();
		for (var _element in rights) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("created");
		json.addString(created);
	}

}

///  The grants on a folder and its ancestors, answered by
///  <code>&lt;folder&gt;/?type=grants</code>.
/// 
///  <p>
///  Only the owner of the space and the admin may ask: a grant says who else is let in, which is
///  nobody else's business.
///  </p>
class GrantList extends _JsonObject {
	///  The grants covering the addressed folder, the nearest one first.
	List<Grant> grants;

	/// Creates a GrantList.
	GrantList({
			this.grants = const [], 
	});

	/// Parses a GrantList from a string source.
	static GrantList? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a GrantList instance from the given reader.
	static GrantList read(JsonReader json) {
		GrantList result = GrantList();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "GrantList";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "grants": {
				json.expectArray();
				grants = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = Grant.read(json);
						if (value != null) {
							grants.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("grants");
		json.startArray();
		for (var _element in grants) {
			_element.writeContent(json);
		}
		json.endArray();
	}

}

///  A named list of users, usable wherever a single user can be named, see issue #49.
/// 
///  <p>
///  Created by any member and owned by its creator; sent to <code>&lt;data&gt;/?action=group</code>
///  to create it or to replace its members, and to <code>&lt;data&gt;/?action=ungroup</code> to
///  remove it.
///  </p>
class Group extends _JsonObject {
	///  The name of the group, following the rules a user name follows.
	String name;

	///  The name of the user who owns the group; answered by the server, ignored in a request.
	String owner;

	///  The names of the users in the group.
	/// 
	///  <p>
	///  A list of messages, not a list of plain strings, see {@link FolderResource#rights}.
	///  </p>
	List<MemberName> members;

	///  When the group was created, an ISO-8601 instant; answered by the server, ignored in a request.
	String created;

	/// Creates a Group.
	Group({
			this.name = "", 
			this.owner = "", 
			this.members = const [], 
			this.created = "", 
	});

	/// Parses a Group from a string source.
	static Group? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a Group instance from the given reader.
	static Group read(JsonReader json) {
		Group result = Group();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "Group";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "name": {
				name = json.expectString();
				break;
			}
			case "owner": {
				owner = json.expectString();
				break;
			}
			case "members": {
				json.expectArray();
				members = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = MemberName.read(json);
						if (value != null) {
							members.add(value);
						}
					}
				}
				break;
			}
			case "created": {
				created = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("name");
		json.addString(name);

		json.addKey("owner");
		json.addString(owner);

		json.addKey("members");
		json.startArray();
		for (var _element in members) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("created");
		json.addString(created);
	}

}

///  The name of a single group member, see {@link Group#members}.
class MemberName extends _JsonObject {
	///  The name of the user.
	String name;

	/// Creates a MemberName.
	MemberName({
			this.name = "", 
	});

	/// Parses a MemberName from a string source.
	static MemberName? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a MemberName instance from the given reader.
	static MemberName read(JsonReader json) {
		MemberName result = MemberName();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "MemberName";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "name": {
				name = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("name");
		json.addString(name);
	}

}

///  What a user of this space may do, sent to <code>&lt;data&gt;/?action=set-permission</code>
///  (issue #83).
/// 
///  <p>
///  The administrator's decision, and the only way a permission ever changes. The last administrator
///  of a space cannot be demoted.
///  </p>
class UserPermission extends _JsonObject {
	///  The name of the user whose permission is set.
	String name;

	///  The role to give them: <code>admin</code>, <code>edit</code>, <code>contribute</code> or <code>view</code>.
	String role;

	///  The clearance to give them: <code>public</code>, <code>nonPrivate</code> or <code>all</code>.
	String clearance;

	///  Whether they may create share links.
	bool mayShare;

	/// Creates a UserPermission.
	UserPermission({
			this.name = "", 
			this.role = "", 
			this.clearance = "", 
			this.mayShare = false, 
	});

	/// Parses a UserPermission from a string source.
	static UserPermission? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a UserPermission instance from the given reader.
	static UserPermission read(JsonReader json) {
		UserPermission result = UserPermission();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "UserPermission";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "name": {
				name = json.expectString();
				break;
			}
			case "role": {
				role = json.expectString();
				break;
			}
			case "clearance": {
				clearance = json.expectString();
				break;
			}
			case "mayShare": {
				mayShare = json.expectBool();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("name");
		json.addString(name);

		json.addKey("role");
		json.addString(role);

		json.addKey("clearance");
		json.addString(clearance);

		json.addKey("mayShare");
		json.addBool(mayShare);
	}

}

///  The groups the caller owns and the groups they are in, answered by
///  <code>&lt;data&gt;/?type=groups</code>.
class GroupList extends _JsonObject {
	///  The groups, those the caller owns first.
	List<Group> groups;

	/// Creates a GroupList.
	GroupList({
			this.groups = const [], 
	});

	/// Parses a GroupList from a string source.
	static GroupList? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a GroupList instance from the given reader.
	static GroupList read(JsonReader json) {
		GroupList result = GroupList();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "GroupList";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "groups": {
				json.expectArray();
				groups = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = Group.read(json);
						if (value != null) {
							groups.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("groups");
		json.startArray();
		for (var _element in groups) {
			_element.writeContent(json);
		}
		json.endArray();
	}

}

///  A user of this server as another user may see them, see {@link UserList}.
/// 
///  <p>
///  The name and the role, and since issue #55 the three things a management screen shows beside
///  them: where the user's library lies, since when they are here, and how many devices they signed
///  in on. Never a token and never a device of theirs — what a device is called and when it was
///  paired is answered to its own owner only, see {@link DeviceList}.
///  </p>
class UserEntry extends _JsonObject {
	///  The user's name, which is what a <code>user:&lt;name&gt;</code> subject names.
	String name;

	///  The user's role: <code>admin</code>, <code>member</code> or <code>guest</code>.
	String role;

	///  The folder below the server's base folder this user's requests are resolved against (issue #55).
	/// 
	///  <p>
	///  Empty for a guest, who has no library of their own, and for the owner of a library that was
	///  never migrated, whose space is the base folder itself.
	///  </p>
	String space;

	///  When the user was created, an ISO-8601 instant; empty if the server never recorded one (issue #55).
	String created;

	///  How many devices the user is signed in on, answered by the server (issue #55).
	int devices;

	///  Which privacy levels this user may see: <code>public</code>, <code>nonPrivate</code> or
	///  <code>all</code> (issue #82).
	String clearance;

	///  Whether this user may create share links (issue #82).
	bool mayShare;

	///  Whether this user is an invitation nobody has accepted yet (issue #89).
	/// 
	///  <p>
	///  An invitation <em>is</em> a pending user: the user is created when the invitation is
	///  issued, with the permission it carries and no name and no device, and the invitation's
	///  link carries the single-use code that adds the first one. Such a user holds nothing until
	///  somebody redeems the code &mdash; they have no device and therefore no token &mdash; and
	///  withdrawing the invitation removes them again.
	///  </p>
	bool pending;

	///  Whom the inviter meant this invitation for, empty where nobody said (issue #89).
	/// 
	///  <p>
	///  The inviter's own memento, see {@link Invitation#recipient}; it stays beside the name once
	///  the person has chosen one, so that "who is 'bob42' again?" has an answer.
	///  </p>
	String recipient;

	///  The name of the user who invited this one, empty for everybody else (issue #89).
	String invitedBy;

	///  The id of the invitation this user came in by, empty for everybody else (issue #89).
	/// 
	///  <p>
	///  What names the invitation at <code>?action=uninvite</code>, so that a pending user can be
	///  withdrawn from the users list itself. It stays as history once the invitation was accepted.
	///  </p>
	String invitation;

	///  The {@link Person#id} of the person of the register this user is, empty for nobody (issue #128).
	/// 
	///  <p>
	///  Derived on every read from the register, where the link is stored as {@link Person#user}:
	///  the two ends of one link, answered from whichever end was asked. An id and not a
	///  {@link Person}, because the client that shows this list has the register already &mdash;
	///  copying name, cover and aliases into every user would say the same thing twice and go stale
	///  the moment somebody is renamed.
	///  </p>
	String person;

	///  What that person is called, empty where {@link #person} is (issue #128).
	/// 
	///  <p>
	///  The one thing a management screen needs beside the id &mdash; "Appears in photos as Anna"
	///  &mdash; so that the users list reads without fetching the register as well. Everything else
	///  about that person is asked of <code>?type=people</code>.
	///  </p>
	String personName;

	///  Since when an authenticator app signs this user in on a new browser, an ISO-8601 instant;
	///  empty while none does (issue #233). Never the secret. Answered to the administrator, who may
	///  remove it (<code>?action=remove-user-sign-in</code>).
	String authenticator;

	///  This user's passkeys (issue #233), in the order they were registered; never a key.
	List<ContactPasskey> passkeys;

	///  This user's proven e-mail addresses (issue #233), each a way to sign in.
	List<ContactAddress> addresses;

	/// Creates a UserEntry.
	UserEntry({
			this.name = "", 
			this.role = "", 
			this.space = "", 
			this.created = "", 
			this.devices = 0, 
			this.clearance = "", 
			this.mayShare = false, 
			this.pending = false, 
			this.recipient = "", 
			this.invitedBy = "", 
			this.invitation = "", 
			this.person = "", 
			this.personName = "", 
			this.authenticator = "", 
			this.passkeys = const [], 
			this.addresses = const [], 
	});

	/// Parses a UserEntry from a string source.
	static UserEntry? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a UserEntry instance from the given reader.
	static UserEntry read(JsonReader json) {
		UserEntry result = UserEntry();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "UserEntry";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "name": {
				name = json.expectString();
				break;
			}
			case "role": {
				role = json.expectString();
				break;
			}
			case "space": {
				space = json.expectString();
				break;
			}
			case "created": {
				created = json.expectString();
				break;
			}
			case "devices": {
				devices = json.expectInt();
				break;
			}
			case "clearance": {
				clearance = json.expectString();
				break;
			}
			case "mayShare": {
				mayShare = json.expectBool();
				break;
			}
			case "pending": {
				pending = json.expectBool();
				break;
			}
			case "recipient": {
				recipient = json.expectString();
				break;
			}
			case "invitedBy": {
				invitedBy = json.expectString();
				break;
			}
			case "invitation": {
				invitation = json.expectString();
				break;
			}
			case "person": {
				person = json.expectString();
				break;
			}
			case "personName": {
				personName = json.expectString();
				break;
			}
			case "authenticator": {
				authenticator = json.expectString();
				break;
			}
			case "passkeys": {
				json.expectArray();
				passkeys = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = ContactPasskey.read(json);
						if (value != null) {
							passkeys.add(value);
						}
					}
				}
				break;
			}
			case "addresses": {
				json.expectArray();
				addresses = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = ContactAddress.read(json);
						if (value != null) {
							addresses.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("name");
		json.addString(name);

		json.addKey("role");
		json.addString(role);

		json.addKey("space");
		json.addString(space);

		json.addKey("created");
		json.addString(created);

		json.addKey("devices");
		json.addNumber(devices);

		json.addKey("clearance");
		json.addString(clearance);

		json.addKey("mayShare");
		json.addBool(mayShare);

		json.addKey("pending");
		json.addBool(pending);

		json.addKey("recipient");
		json.addString(recipient);

		json.addKey("invitedBy");
		json.addString(invitedBy);

		json.addKey("invitation");
		json.addString(invitation);

		json.addKey("person");
		json.addString(person);

		json.addKey("personName");
		json.addString(personName);

		json.addKey("authenticator");
		json.addString(authenticator);

		json.addKey("passkeys");
		json.startArray();
		for (var _element in passkeys) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("addresses");
		json.startArray();
		for (var _element in addresses) {
			_element.writeContent(json);
		}
		json.endArray();
	}

}

///  The users of this server, answered by <code>&lt;data&gt;/?type=users</code>.
/// 
///  <p>
///  Needed to share: a member picks whom to grant something to. Members and the admin may ask,
///  guests and anonymous callers may not.
///  </p>
class UserList extends _JsonObject {
	///  The users, in the order they were created.
	List<UserEntry> users;

	///  How many share links were deleted along with a removed user (issues #84, #217).
	/// 
	///  <p>
	///  Answered by <code>&lt;data&gt;/?action=remove-user</code> only, and <code>0</code>
	///  everywhere else: removing somebody takes back what they handed out, and the answer says how
	///  much that was, so that nobody has to guess.
	///  </p>
	int revokedLinks;

	/// Creates a UserList.
	UserList({
			this.users = const [], 
			this.revokedLinks = 0, 
	});

	/// Parses a UserList from a string source.
	static UserList? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a UserList instance from the given reader.
	static UserList read(JsonReader json) {
		UserList result = UserList();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "UserList";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "users": {
				json.expectArray();
				users = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = UserEntry.read(json);
						if (value != null) {
							users.add(value);
						}
					}
				}
				break;
			}
			case "revokedLinks": {
				revokedLinks = json.expectInt();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("users");
		json.startArray();
		for (var _element in users) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("revokedLinks");
		json.addNumber(revokedLinks);
	}

}

///  A device somebody paired with this server, see issue #55.
/// 
///  <p>
///  Answered by <code>&lt;data&gt;/?type=devices</code> and sent to
///  <code>&lt;data&gt;/?action=unpair</code>, which names the device to sign out by its {@link #id}.
///  A caller only ever sees and unpairs devices of their own: the administrator manages the users of
///  this server, not other people's phones.
///  </p>
/// 
///  <p>
///  The token is never part of this message, and neither is its hash: a device is named by its id,
///  which is a name and not a secret.
///  </p>
class DeviceEntry extends _JsonObject {
	///  The short id of the device, assigned when it was paired; what names it in a request.
	String id;

	///  The name the device announced itself with when it was paired.
	String name;

	///  When the device was paired, an ISO-8601 instant; answered by the server, ignored in a request.
	String created;

	///  Whether this is the device the request came from; answered by the server, ignored in a request.
	/// 
	///  <p>
	///  True on exactly one entry of a listing, so that the app can say "this device" and warn before
	///  signing it out — which is allowed, and is how a device signs itself out for good.
	///  </p>
	bool current;

	/// Creates a DeviceEntry.
	DeviceEntry({
			this.id = "", 
			this.name = "", 
			this.created = "", 
			this.current = false, 
	});

	/// Parses a DeviceEntry from a string source.
	static DeviceEntry? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a DeviceEntry instance from the given reader.
	static DeviceEntry read(JsonReader json) {
		DeviceEntry result = DeviceEntry();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "DeviceEntry";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "id": {
				id = json.expectString();
				break;
			}
			case "name": {
				name = json.expectString();
				break;
			}
			case "created": {
				created = json.expectString();
				break;
			}
			case "current": {
				current = json.expectBool();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("id");
		json.addString(id);

		json.addKey("name");
		json.addString(name);

		json.addKey("created");
		json.addString(created);

		json.addKey("current");
		json.addBool(current);
	}

}

///  The caller's own devices, answered by <code>&lt;data&gt;/?type=devices</code> and by
///  <code>&lt;data&gt;/?action=unpair</code>, see issue #55.
class DeviceList extends _JsonObject {
	///  The devices, in the order they were paired.
	List<DeviceEntry> devices;

	///  When the caller's backup code was made, empty while they have none (issue #92).
	/// 
	///  <p>
	///  Never the code itself — that is answered exactly once, when it is made. What the list
	///  says is only whether there <em>is</em> one and since when, which is what the devices section
	///  shows and what the sign-out warning needs: signing out of one's last device is a door that
	///  locks behind one, unless a backup code is lying in a drawer.
	///  </p>
	String backupCodeCreated;

	///  The caller's own ways to sign in on a new browser besides a code (issue #233): their
	///  authenticator app and their passkeys, which they set up and remove with the actions a contact
	///  uses (<code>totp-setup</code>, <code>passkey-register</code>, <code>remove-sign-in</code>);
	///  what the sign-out warning names among the ways back.
	ContactSignIns? signIns;

	/// Creates a DeviceList.
	DeviceList({
			this.devices = const [], 
			this.backupCodeCreated = "", 
			this.signIns, 
	});

	/// Parses a DeviceList from a string source.
	static DeviceList? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a DeviceList instance from the given reader.
	static DeviceList read(JsonReader json) {
		DeviceList result = DeviceList();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "DeviceList";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "devices": {
				json.expectArray();
				devices = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = DeviceEntry.read(json);
						if (value != null) {
							devices.add(value);
						}
					}
				}
				break;
			}
			case "backupCodeCreated": {
				backupCodeCreated = json.expectString();
				break;
			}
			case "signIns": {
				signIns = json.tryNull() ? null : ContactSignIns.read(json);
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("devices");
		json.startArray();
		for (var _element in devices) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("backupCodeCreated");
		json.addString(backupCodeCreated);

		var _signIns = signIns;
		if (_signIns != null) {
			json.addKey("signIns");
			_signIns.writeContent(json);
		}
	}

}

///  What a request to <code>&lt;data&gt;/?action=device-code</code> may carry, see issue #89.
/// 
///  <p>
///  Nothing, and that is the ordinary case: a code for a further device of one's own needs no body,
///  because the token already says who is asking. An administrator may name somebody else instead —
///  the <em>recovery code</em> for a person who cleared their browser or reinstalled the app and
///  lost every device they had. It is the same code with the same ten minutes and the same single
///  use; only its target differs, and it still dies with the device that issued it.
///  </p>
class DeviceCodeRequest extends _JsonObject {
	///  The user the code signs in, empty for the caller themselves.
	/// 
	///  <p>
	///  Only an administrator of the space may name somebody other than themselves; a user this
	///  space does not know is answered <code>404</code>.
	///  </p>
	String userName;

	/// Creates a DeviceCodeRequest.
	DeviceCodeRequest({
			this.userName = "", 
	});

	/// Parses a DeviceCodeRequest from a string source.
	static DeviceCodeRequest? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a DeviceCodeRequest instance from the given reader.
	static DeviceCodeRequest read(JsonReader json) {
		DeviceCodeRequest result = DeviceCodeRequest();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "DeviceCodeRequest";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "userName": {
				userName = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("userName");
		json.addString(userName);
	}

}

///  The answer to <code>&lt;data&gt;/?action=device-code</code>: a code to type on a further device
///  of one's own, see issue #65.
/// 
///  <p>
///  A device credential, never an invitation: whoever types this code is signed in as the user who
///  asked for it, so it is deliberately nothing that can be forwarded — no link, no URL and no
///  bearer token, but eight characters shown on the screen of a device that is already signed in.
///  It lives ten minutes and it works once, and the device it pairs appears in
///  {@link DeviceList} at once, where it can be signed out again.
///  </p>
/// 
///  <p>
///  The one and only time the {@link #code} is answered; the server keeps its hash and can never
///  show it again. A code that was not typed in time is simply asked for anew.
///  </p>
class DeviceCodeCreated extends _JsonObject {
	///  The code to type on the other device, grouped as <code>XXXX-XXXX</code>; the dash is decoration.
	String code;

	///  When the code stops working, an ISO-8601 instant; ten minutes after it was issued.
	/// 
	///  <p>
	///  <b>Empty means never</b> (issue #92): a <em>backup code</em> is the one code that does not
	///  run out, because it is written down today for a day nobody can foresee. It is sixteen
	///  characters instead of eight for exactly that reason, it is still single-use, and it is
	///  withdrawn by making a new one or by
	///  <code>&lt;data&gt;/?action=revoke-backup-code</code>.
	///  </p>
	String expires;

	/// Creates a DeviceCodeCreated.
	DeviceCodeCreated({
			this.code = "", 
			this.expires = "", 
	});

	/// Parses a DeviceCodeCreated from a string source.
	static DeviceCodeCreated? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a DeviceCodeCreated instance from the given reader.
	static DeviceCodeCreated read(JsonReader json) {
		DeviceCodeCreated result = DeviceCodeCreated();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "DeviceCodeCreated";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "code": {
				code = json.expectString();
				break;
			}
			case "expires": {
				expires = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("code");
		json.addString(code);

		json.addKey("expires");
		json.addString(expires);
	}

}

///  The answer to <code>&lt;video&gt;?type=media-url&amp;for=video|teaser|original</code>: an address
///  a player may fetch without the <code>Authorization</code> header, see issue #185.
/// 
///  <p>
///  On the web the app hands a video to an HTML <code>&lt;video&gt;</code> element, which fetches the
///  address itself and cannot send the device's bearer. So the device asks, with its bearer, for a
///  short-lived signature over exactly this path and this kind of file, and the element fetches the
///  ordinary address with <code>&amp;media=&lt;signature&gt;</code> appended. The rights are checked
///  when the signature is issued, exactly as for the plain request; a request carrying it is served
///  that one file and nothing else. The device token itself never appears in an address.
///  </p>
class MediaUrl extends _JsonObject {
	///  The address to play: the ordinary address of the file, path-absolute
	///  (<code>/valbum/data/2026/a.mp4?type=video&amp;media=…</code>), carrying {@link #media}.
	String url;

	///  The value of the <code>media</code> parameter alone, for a client that builds the address
	///  itself (the app appends it to the address it already has, so a proxy that rewrites the
	///  path changes nothing).
	String media;

	///  When the signature stops working, an ISO-8601 instant; ten minutes after it was issued.
	String expires;

	/// Creates a MediaUrl.
	MediaUrl({
			this.url = "", 
			this.media = "", 
			this.expires = "", 
	});

	/// Parses a MediaUrl from a string source.
	static MediaUrl? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a MediaUrl instance from the given reader.
	static MediaUrl read(JsonReader json) {
		MediaUrl result = MediaUrl();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "MediaUrl";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "url": {
				url = json.expectString();
				break;
			}
			case "media": {
				media = json.expectString();
				break;
			}
			case "expires": {
				expires = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("url");
		json.addString(url);

		json.addKey("media");
		json.addString(media);

		json.addKey("expires");
		json.addString(expires);
	}

}

///  The renaming of a {@link Group}, sent to <code>&lt;data&gt;/?action=regroup</code>, see issue #55.
/// 
///  <p>
///  A rename is its own request because it is more than a change of the group's name: every grant
///  made out to the group is rewritten in the same step, so that nothing that was shared with the
///  group stops working because it was given a better name. The answer is the renamed group, as
///  <code>?action=group</code> answers it.
///  </p>
class GroupRename extends _JsonObject {
	///  The name of the group to rename.
	String name;

	///  The name it should have, following the rules a user name follows.
	String newName;

	/// Creates a GroupRename.
	GroupRename({
			this.name = "", 
			this.newName = "", 
	});

	/// Parses a GroupRename from a string source.
	static GroupRename? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a GroupRename instance from the given reader.
	static GroupRename read(JsonReader json) {
		GroupRename result = GroupRename();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "GroupRename";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "name": {
				name = json.expectString();
				break;
			}
			case "newName": {
				newName = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("name");
		json.addString(name);

		json.addKey("newName");
		json.addString(newName);
	}

}

///  A share link: a scoped token opening one subtree to whoever holds it, see issue #51.
/// 
///  <p>
///  Sent to <code>&lt;folder&gt;/?action=share</code> to create one, where the target is taken from
///  the URL and whatever the body says about {@link #path} is ignored; answered by
///  <code>&lt;folder&gt;/?type=shares</code> and by <code>&lt;folder&gt;/?action=unshare</code>,
///  which names the link to delete by its {@link #id} and answers it as it was before it was
///  deleted (issue #217).
///  </p>
/// 
///  <p>
///  Sent to <code>&lt;folder&gt;/?action=edit-share</code> to change the options of the link of the
///  given {@link #id} in place (issue #269): {@link #label}, {@link #expires}, {@link #rights},
///  {@link #maxPrivacy}, {@link #minRating} and {@link #photoLabel} are replaced by what the request
///  says, everything else is ignored. The token stays the same, and the next request through the
///  link sees the new options. Answered with the link as {@link ShareLinkList} lists it.
///  </p>
/// 
///  <p>
///  The token is never part of this message: it is answered exactly once, in a
///  {@link ShareLinkCreated}, and the server stores nothing but its hash.
///  </p>
class ShareLink extends _JsonObject {
	///  The short id of the link; answered by the server, and what names it in a request.
	String id;

	///  The label the link was created with, shown wherever the link is listed.
	String label;

	///  When the link expires, an ISO-8601 instant; empty if it never does.
	String expires;

	///  The highest {@link ImagePart#privacy} the link shows: <code>0</code>..<code>2</code>.
	int maxPrivacy;

	///  The lowest {@link ImagePart#rating} the link shows: <code>-2</code>..<code>2</code>.
	int minRating;

	///  What the link allows: <code>view</code>, <code>download</code>, <code>contribute</code>.
	/// 
	///  <p>
	///  Never <code>edit</code>: a link is not an account. An empty list means <code>view</code>.
	///  </p>
	List<RightName> rights;

	///  The path of the link's target inside the space; answered by the server.
	String path;

	///  The name of the user who created the link; answered by the server (issue #84).
	/// 
	///  <p>
	///  A link belongs to whoever handed it out: they see it in the listing of the folder and may
	///  withdraw it, and so may an administrator of the space. Empty for a link made before this
	///  field existed, which only an administrator sees.
	///  </p>
	String createdBy;

	///  When the link was created, an ISO-8601 instant; answered by the server.
	String created;

	///  Always empty since issue #217: a deleted link is gone and never answered. Kept so that an app
	///  built before reads every link as live.
	String revoked;

	///  Whether the link is anonymous (the default) or personal, see issue #198.
	/// 
	///  <p>
	///  An anonymous link with {@link #recipients} is refused.
	///  </p>
	ShareType type;

	///  Who an addressed personal link was sent to, see {@link ShareRecipient} and issue #198.
	/// 
	///  <p>
	///  Empty for an anonymous and for an open personal link.
	///  </p>
	List<ShareRecipient> recipients;

	///  The one {@link ImagePart#labels label} whose photographs the link shows, empty for the whole
	///  album, see issue #213.
	/// 
	///  <p>
	///  Stored on the link and frozen there like {@link #maxPrivacy} and {@link #minRating}: a
	///  photograph without the label does not exist for the link &mdash; not in the album, not as a
	///  thumbnail, a rendition, an original or in a zip, and not as the cover of its card &mdash; and
	///  the privacy level, the rating floor and the trash still apply on top. Given on a link to an
	///  album only (a folder of folders is refused, labels being the statement of one album); a
	///  rename of the label in that album by <code>?action=relabel</code> carries the link along, a
	///  removal of the label leaves the link showing nothing. An upload through the link carries the
	///  label, so that the link shows what was sent through it.
	///  </p>
	String photoLabel;

	///  Whether the link is a personal link only its recipients open, see issue #203; answered by the
	///  server.
	/// 
	///  <p>
	///  Stays true when every recipient was deleted from the space's contacts: an addressed link never
	///  becomes open by losing its recipients.
	///  </p>
	bool addressed;

	///  Who came in through a personal link without being one of its {@link #recipients}: the
	///  visitors of an open personal link, see issue #203; answered by the server, empty for every
	///  other link.
	List<LinkVisitor> visitors;

	///  The title of the shared folder, empty where it has none or is gone; answered by
	///  <code>&lt;data&gt;/?type=space-shares</code> only, see issue #269.
	String title;

	///  How many photographs were added through the link that the space still holds, by whoever
	///  came in through it; answered by <code>&lt;data&gt;/?type=space-shares</code> only, see
	///  issue #269 and {@link LinkVisitor#uploads}.
	int uploads;

	///  The labels of the shared album, which {@link #photoLabel} may be edited to; empty for a folder
	///  of folders. Answered by <code>&lt;data&gt;/?type=space-shares</code> only, see issue #269.
	List<LabelName> albumLabels;

	/// Creates a ShareLink.
	ShareLink({
			this.id = "", 
			this.label = "", 
			this.expires = "", 
			this.maxPrivacy = 0, 
			this.minRating = 0, 
			this.rights = const [], 
			this.path = "", 
			this.createdBy = "", 
			this.created = "", 
			this.revoked = "", 
			this.type = ShareType.anonymous, 
			this.recipients = const [], 
			this.photoLabel = "", 
			this.addressed = false, 
			this.visitors = const [], 
			this.title = "", 
			this.uploads = 0, 
			this.albumLabels = const [], 
	});

	/// Parses a ShareLink from a string source.
	static ShareLink? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a ShareLink instance from the given reader.
	static ShareLink read(JsonReader json) {
		ShareLink result = ShareLink();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "ShareLink";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "id": {
				id = json.expectString();
				break;
			}
			case "label": {
				label = json.expectString();
				break;
			}
			case "expires": {
				expires = json.expectString();
				break;
			}
			case "maxPrivacy": {
				maxPrivacy = json.expectInt();
				break;
			}
			case "minRating": {
				minRating = json.expectInt();
				break;
			}
			case "rights": {
				json.expectArray();
				rights = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = RightName.read(json);
						if (value != null) {
							rights.add(value);
						}
					}
				}
				break;
			}
			case "path": {
				path = json.expectString();
				break;
			}
			case "createdBy": {
				createdBy = json.expectString();
				break;
			}
			case "created": {
				created = json.expectString();
				break;
			}
			case "revoked": {
				revoked = json.expectString();
				break;
			}
			case "type": {
				type = readShareType(json);
				break;
			}
			case "recipients": {
				json.expectArray();
				recipients = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = ShareRecipient.read(json);
						if (value != null) {
							recipients.add(value);
						}
					}
				}
				break;
			}
			case "photoLabel": {
				photoLabel = json.expectString();
				break;
			}
			case "addressed": {
				addressed = json.expectBool();
				break;
			}
			case "visitors": {
				json.expectArray();
				visitors = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = LinkVisitor.read(json);
						if (value != null) {
							visitors.add(value);
						}
					}
				}
				break;
			}
			case "title": {
				title = json.expectString();
				break;
			}
			case "uploads": {
				uploads = json.expectInt();
				break;
			}
			case "albumLabels": {
				json.expectArray();
				albumLabels = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = LabelName.read(json);
						if (value != null) {
							albumLabels.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("id");
		json.addString(id);

		json.addKey("label");
		json.addString(label);

		json.addKey("expires");
		json.addString(expires);

		json.addKey("maxPrivacy");
		json.addNumber(maxPrivacy);

		json.addKey("minRating");
		json.addNumber(minRating);

		json.addKey("rights");
		json.startArray();
		for (var _element in rights) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("path");
		json.addString(path);

		json.addKey("createdBy");
		json.addString(createdBy);

		json.addKey("created");
		json.addString(created);

		json.addKey("revoked");
		json.addString(revoked);

		json.addKey("type");
		writeShareType(json, type);

		json.addKey("recipients");
		json.startArray();
		for (var _element in recipients) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("photoLabel");
		json.addString(photoLabel);

		json.addKey("addressed");
		json.addBool(addressed);

		json.addKey("visitors");
		json.startArray();
		for (var _element in visitors) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("title");
		json.addString(title);

		json.addKey("uploads");
		json.addNumber(uploads);

		json.addKey("albumLabels");
		json.startArray();
		for (var _element in albumLabels) {
			_element.writeContent(json);
		}
		json.endArray();
	}

}

///  A contact who came in through a personal link, see {@link ShareLink#visitors} and issue #203.
class LinkVisitor extends _JsonObject {
	///  The id of the contact.
	String contact;

	///  The name the space gives the contact.
	String name;

	///  When the contact first came in through the link, an ISO-8601 instant.
	String firstSeen;

	///  When the contact last came in through the link, to the hour.
	String lastSeen;

	///  How many photographs the contact added through the link that the space still holds: the
	///  entries of the <code>.hashes.json</code> sidecars attributed to the contact and recorded with
	///  this link.
	int uploads;

	///  When the contact was shut out of this link, empty while they are not.
	String shutOut;

	///  Whether the link lets the contact in now: not shut out of it, not shut out of the space, and
	///  the link still open to them &mdash; the rule of the overview of issue #267, regardless of
	///  the link's expiry. What the "by person" view of the shares of issue #269 groups by.
	bool admitted;

	/// Creates a LinkVisitor.
	LinkVisitor({
			this.contact = "", 
			this.name = "", 
			this.firstSeen = "", 
			this.lastSeen = "", 
			this.uploads = 0, 
			this.shutOut = "", 
			this.admitted = false, 
	});

	/// Parses a LinkVisitor from a string source.
	static LinkVisitor? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a LinkVisitor instance from the given reader.
	static LinkVisitor read(JsonReader json) {
		LinkVisitor result = LinkVisitor();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "LinkVisitor";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "contact": {
				contact = json.expectString();
				break;
			}
			case "name": {
				name = json.expectString();
				break;
			}
			case "firstSeen": {
				firstSeen = json.expectString();
				break;
			}
			case "lastSeen": {
				lastSeen = json.expectString();
				break;
			}
			case "uploads": {
				uploads = json.expectInt();
				break;
			}
			case "shutOut": {
				shutOut = json.expectString();
				break;
			}
			case "admitted": {
				admitted = json.expectBool();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("contact");
		json.addString(contact);

		json.addKey("name");
		json.addString(name);

		json.addKey("firstSeen");
		json.addString(firstSeen);

		json.addKey("lastSeen");
		json.addString(lastSeen);

		json.addKey("uploads");
		json.addNumber(uploads);

		json.addKey("shutOut");
		json.addString(shutOut);

		json.addKey("admitted");
		json.addBool(admitted);
	}

}

///  The share links on a folder and its ancestors, answered by
///  <code>&lt;folder&gt;/?type=shares</code>.
/// 
///  <p>
///  Only the owner of the space and the admin may ask, and no answer ever carries a token.
///  </p>
class ShareLinkList extends _JsonObject {
	///  The links covering the addressed folder, the nearest one first.
	List<ShareLink> links;

	/// Creates a ShareLinkList.
	ShareLinkList({
			this.links = const [], 
	});

	/// Parses a ShareLinkList from a string source.
	static ShareLinkList? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a ShareLinkList instance from the given reader.
	static ShareLinkList read(JsonReader json) {
		ShareLinkList result = ShareLinkList();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "ShareLinkList";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "links": {
				json.expectArray();
				links = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = ShareLink.read(json);
						if (value != null) {
							links.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("links");
		json.startArray();
		for (var _element in links) {
			_element.writeContent(json);
		}
		json.endArray();
	}

}

///  The answer to <code>&lt;folder&gt;/?action=share</code>: the new link, with its token.
/// 
///  <p>
///  The one and only time the {@link #token} is answered; the server keeps its hash and can never
///  show it again. A lost link is withdrawn and created anew.
///  </p>
class ShareLinkCreated extends _JsonObject {
	///  The link that was created, as {@link ShareLinkList} lists it.
	ShareLink? link;

	///  The token to open the link with, answered exactly once and never stored.
	String token;

	///  The link's path on this server: <code>&lt;context&gt;/s/&lt;token&gt;/</code>.
	String url;

	///  For an addressed personal link, one link of their own per recipient (issue #198).
	/// 
	///  <p>
	///  Answered exactly once, like {@link #token}: by <code>?action=share</code> for every
	///  recipient and by <code>?action=resend</code> for the one recipient sent to again. The link's
	///  own {@link #token} opens nothing without a contact credential; these are what the sharer
	///  sends.
	///  </p>
	List<RecipientLink> recipients;

	/// Creates a ShareLinkCreated.
	ShareLinkCreated({
			this.link, 
			this.token = "", 
			this.url = "", 
			this.recipients = const [], 
	});

	/// Parses a ShareLinkCreated from a string source.
	static ShareLinkCreated? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a ShareLinkCreated instance from the given reader.
	static ShareLinkCreated read(JsonReader json) {
		ShareLinkCreated result = ShareLinkCreated();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "ShareLinkCreated";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "link": {
				link = json.tryNull() ? null : ShareLink.read(json);
				break;
			}
			case "token": {
				token = json.expectString();
				break;
			}
			case "url": {
				url = json.expectString();
				break;
			}
			case "recipients": {
				json.expectArray();
				recipients = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = RecipientLink.read(json);
						if (value != null) {
							recipients.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		var _link = link;
		if (_link != null) {
			json.addKey("link");
			_link.writeContent(json);
		}

		json.addKey("token");
		json.addString(token);

		json.addKey("url");
		json.addString(url);

		json.addKey("recipients");
		json.startArray();
		for (var _element in recipients) {
			_element.writeContent(json);
		}
		json.endArray();
	}

}

///  The kind of a share link, see {@link ShareLink#type} and issue #198.
enum ShareType {
	///  Whoever holds the link opens it, as every link did before issue #198; the default, and what a
	///  link stored without a type is.
	anonymous,
	///  The person behind the link says who they are: a contact of the space.
	/// 
	///  <p>
	///  With {@link ShareLink#recipients} it is <em>addressed</em>: only those contacts get in, each
	///  through a link of their own. Without, it is <em>open</em>: anybody who proves an address gets
	///  in (issues #199 and #200), and a contact the space already recognises does.
	///  </p>
	personal,
}

/// Writes a value of ShareType to a JSON stream.
void writeShareType(JsonSink json, ShareType value) {
	switch (value) {
		case ShareType.anonymous: json.addString("ANONYMOUS"); break;
		case ShareType.personal: json.addString("PERSONAL"); break;
		default: throw ("No such literal: " + value.name);
	}
}

/// Reads a value of ShareType from a JSON stream.
ShareType readShareType(JsonReader json) {
	switch (json.expectString()) {
		case "ANONYMOUS": return ShareType.anonymous;
		case "PERSONAL": return ShareType.personal;
		default: return ShareType.anonymous;
	}
}

///  A recipient of a personal share link, see {@link ShareLink#recipients} and issue #198.
/// 
///  <p>
///  In a request either an existing contact named by {@link #contact}, or a new one described by
///  {@link #name} and {@link #addresses}; a new contact whose address the register already holds
///  <em>is</em> that contact. In an answer the contact as the register knows it, and what became of
///  the recipient's own link &mdash; never its token.
///  </p>
class ShareRecipient extends _JsonObject {
	///  The id of the contact; empty in a request describing a new one.
	String contact;

	///  The name the space gives the contact; a new contact without one is named by its first address.
	String name;

	///  The contact's addresses: what a new contact is created with, and what it holds.
	List<ContactAddress> addresses;

	///  When the recipient's current link was issued, an ISO-8601 instant; answered by the server.
	String issued;

	///  When the recipient's current link was first opened, empty while it was not; answered by the server.
	String opened;

	///  When the contact was shut out of this link, empty while they are not; answered by the server.
	String shutOut;

	///  When the recipient first came in through this link, an ISO-8601 instant; empty while they
	///  never did. Unlike {@link #opened} it is kept when the link is sent again (issue #203).
	String firstOpened;

	///  When the recipient last came in through this link, to the hour; empty while they never did (issue #203).
	String lastSeen;

	///  How many photographs the recipient added through this link that the space still holds, see
	///  {@link LinkVisitor#uploads} and issue #203.
	int uploads;

	///  Whether the link lets the recipient in now, see {@link LinkVisitor#admitted} and issue #269.
	bool admitted;

	/// Creates a ShareRecipient.
	ShareRecipient({
			this.contact = "", 
			this.name = "", 
			this.addresses = const [], 
			this.issued = "", 
			this.opened = "", 
			this.shutOut = "", 
			this.firstOpened = "", 
			this.lastSeen = "", 
			this.uploads = 0, 
			this.admitted = false, 
	});

	/// Parses a ShareRecipient from a string source.
	static ShareRecipient? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a ShareRecipient instance from the given reader.
	static ShareRecipient read(JsonReader json) {
		ShareRecipient result = ShareRecipient();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "ShareRecipient";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "contact": {
				contact = json.expectString();
				break;
			}
			case "name": {
				name = json.expectString();
				break;
			}
			case "addresses": {
				json.expectArray();
				addresses = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = ContactAddress.read(json);
						if (value != null) {
							addresses.add(value);
						}
					}
				}
				break;
			}
			case "issued": {
				issued = json.expectString();
				break;
			}
			case "opened": {
				opened = json.expectString();
				break;
			}
			case "shutOut": {
				shutOut = json.expectString();
				break;
			}
			case "firstOpened": {
				firstOpened = json.expectString();
				break;
			}
			case "lastSeen": {
				lastSeen = json.expectString();
				break;
			}
			case "uploads": {
				uploads = json.expectInt();
				break;
			}
			case "admitted": {
				admitted = json.expectBool();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("contact");
		json.addString(contact);

		json.addKey("name");
		json.addString(name);

		json.addKey("addresses");
		json.startArray();
		for (var _element in addresses) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("issued");
		json.addString(issued);

		json.addKey("opened");
		json.addString(opened);

		json.addKey("shutOut");
		json.addString(shutOut);

		json.addKey("firstOpened");
		json.addString(firstOpened);

		json.addKey("lastSeen");
		json.addString(lastSeen);

		json.addKey("uploads");
		json.addNumber(uploads);

		json.addKey("admitted");
		json.addBool(admitted);
	}

}

///  The link of one recipient of a personal share link, answered exactly once (issue #198).
class RecipientLink extends _JsonObject {
	///  The id of the contact the link is for.
	String contact;

	///  The name the space gives the contact.
	String name;

	///  The contact's addresses, so that the app can offer a <code>mailto:</code> or a chat per address.
	List<ContactAddress> addresses;

	///  The recipient's own token, answered exactly once and never stored.
	String token;

	///  The recipient's own link on this server: <code>&lt;context&gt;[/&lt;space&gt;]/s/&lt;token&gt;/</code>.
	String url;

	/// Creates a RecipientLink.
	RecipientLink({
			this.contact = "", 
			this.name = "", 
			this.addresses = const [], 
			this.token = "", 
			this.url = "", 
	});

	/// Parses a RecipientLink from a string source.
	static RecipientLink? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a RecipientLink instance from the given reader.
	static RecipientLink read(JsonReader json) {
		RecipientLink result = RecipientLink();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "RecipientLink";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "contact": {
				contact = json.expectString();
				break;
			}
			case "name": {
				name = json.expectString();
				break;
			}
			case "addresses": {
				json.expectArray();
				addresses = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = ContactAddress.read(json);
						if (value != null) {
							addresses.add(value);
						}
					}
				}
				break;
			}
			case "token": {
				token = json.expectString();
				break;
			}
			case "url": {
				url = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("contact");
		json.addString(contact);

		json.addKey("name");
		json.addString(name);

		json.addKey("addresses");
		json.startArray();
		for (var _element in addresses) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("token");
		json.addString(token);

		json.addKey("url");
		json.addString(url);
	}

}

///  What an address of a contact is, see {@link ContactAddress} and issue #198.
enum AddressKind {
	///  An e-mail address, stored lower-cased.
	email,
	///  A phone number, stored in E.164 (<code>+4917…</code>) where the input says its country, else as given.
	phone,
}

/// Writes a value of AddressKind to a JSON stream.
void writeAddressKind(JsonSink json, AddressKind value) {
	switch (value) {
		case AddressKind.email: json.addString("EMAIL"); break;
		case AddressKind.phone: json.addString("PHONE"); break;
		default: throw ("No such literal: " + value.name);
	}
}

/// Reads a value of AddressKind from a JSON stream.
AddressKind readAddressKind(JsonReader json) {
	switch (json.expectString()) {
		case "EMAIL": return AddressKind.email;
		case "PHONE": return AddressKind.phone;
		default: return AddressKind.email;
	}
}

///  One way to reach a contact, see {@link Contact#addresses} and issue #198.
class ContactAddress extends _JsonObject {
	///  E-mail or phone.
	AddressKind kind;

	///  The address, normalised by the server.
	/// 
	///  <p>
	///  In a request an e-mail address may be written in the full form
	///  <code>Tante Petra &lt;petra@gmx.de&gt;</code>; the name then names a new contact that has none.
	///  </p>
	String value;

	///  Whether the contact proved the address (#199, #200), rather than the sharer giving it; answered by the server.
	bool proven;

	/// Creates a ContactAddress.
	ContactAddress({
			this.kind = AddressKind.email, 
			this.value = "", 
			this.proven = false, 
	});

	/// Parses a ContactAddress from a string source.
	static ContactAddress? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a ContactAddress instance from the given reader.
	static ContactAddress read(JsonReader json) {
		ContactAddress result = ContactAddress();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "ContactAddress";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "kind": {
				kind = readAddressKind(json);
				break;
			}
			case "value": {
				value = json.expectString();
				break;
			}
			case "proven": {
				proven = json.expectBool();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("kind");
		writeAddressKind(json, kind);

		json.addKey("value");
		json.addString(value);

		json.addKey("proven");
		json.addBool(proven);
	}

}

///  A person behind a personal share link: a contact of the space, see issue #198.
/// 
///  <p>
///  A contact is not a user: no role, no device, no clearance. What they may see and do is exactly
///  what the link they opened allows. Stored in <code>&lt;space&gt;/.valbum/contacts.json</code> and
///  answered by <code>&lt;data&gt;/?type=contacts</code> to every signed-in member of the space
///  &mdash; "when you share photos, you also share contacts" &mdash; and never to a link or an
///  anonymous caller.
///  </p>
class Contact extends _JsonObject {
	///  The id of the contact; an upload of theirs is attributed to <code>contact:&lt;id&gt;</code>.
	String id;

	///  The name the space gives the contact ("Tante Petra"); what their uploads are labelled with.
	String name;

	///  The name the contact gave themselves at the first open, empty while they gave none.
	String displayName;

	///  The contact's addresses, no two contacts sharing one.
	List<ContactAddress> addresses;

	///  When the contact was entered, an ISO-8601 instant.
	String created;

	///  The member who entered the contact; <code>link:&lt;share id&gt;</code> for the visitor of an
	///  open personal link who entered themselves by proving an address (issue #199).
	String createdBy;

	///  When the contact first opened a link, empty while they never did.
	String firstSeen;

	///  When the contact was last seen, to the hour; empty while they never were.
	String lastSeen;

	///  When the contact was shut out of every link of the space, empty while they are not.
	String blocked;

	///  The browsers the contact is recognised on: their contact credentials, never a secret.
	List<ContactSession> sessions;

	///  How many photographs the contact added that the space still holds, through any link: the
	///  entries of the space's <code>.hashes.json</code> sidecars attributed to
	///  <code>contact:&lt;id&gt;</code>, see issue #203.
	int uploads;

	///  Since when an authenticator app signs the contact in, an ISO-8601 instant; empty while none
	///  does (issue #208). Never the secret.
	String authenticator;

	///  The contact's passkeys (issue #204), in the order they were registered.
	List<ContactPasskey> passkeys;

	///  When the contact's own overview link was issued (issue #267), an ISO-8601 instant; empty
	///  while they have none. Never the token, which is answered once by
	///  <code>?action=overview-link</code>.
	String overviewIssued;

	///  When the contact's current overview link was first opened, empty while it never was (issue #267).
	String overviewOpened;

	/// Creates a Contact.
	Contact({
			this.id = "", 
			this.name = "", 
			this.displayName = "", 
			this.addresses = const [], 
			this.created = "", 
			this.createdBy = "", 
			this.firstSeen = "", 
			this.lastSeen = "", 
			this.blocked = "", 
			this.sessions = const [], 
			this.uploads = 0, 
			this.authenticator = "", 
			this.passkeys = const [], 
			this.overviewIssued = "", 
			this.overviewOpened = "", 
	});

	/// Parses a Contact from a string source.
	static Contact? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a Contact instance from the given reader.
	static Contact read(JsonReader json) {
		Contact result = Contact();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "Contact";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "id": {
				id = json.expectString();
				break;
			}
			case "name": {
				name = json.expectString();
				break;
			}
			case "displayName": {
				displayName = json.expectString();
				break;
			}
			case "addresses": {
				json.expectArray();
				addresses = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = ContactAddress.read(json);
						if (value != null) {
							addresses.add(value);
						}
					}
				}
				break;
			}
			case "created": {
				created = json.expectString();
				break;
			}
			case "createdBy": {
				createdBy = json.expectString();
				break;
			}
			case "firstSeen": {
				firstSeen = json.expectString();
				break;
			}
			case "lastSeen": {
				lastSeen = json.expectString();
				break;
			}
			case "blocked": {
				blocked = json.expectString();
				break;
			}
			case "sessions": {
				json.expectArray();
				sessions = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = ContactSession.read(json);
						if (value != null) {
							sessions.add(value);
						}
					}
				}
				break;
			}
			case "uploads": {
				uploads = json.expectInt();
				break;
			}
			case "authenticator": {
				authenticator = json.expectString();
				break;
			}
			case "passkeys": {
				json.expectArray();
				passkeys = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = ContactPasskey.read(json);
						if (value != null) {
							passkeys.add(value);
						}
					}
				}
				break;
			}
			case "overviewIssued": {
				overviewIssued = json.expectString();
				break;
			}
			case "overviewOpened": {
				overviewOpened = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("id");
		json.addString(id);

		json.addKey("name");
		json.addString(name);

		json.addKey("displayName");
		json.addString(displayName);

		json.addKey("addresses");
		json.startArray();
		for (var _element in addresses) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("created");
		json.addString(created);

		json.addKey("createdBy");
		json.addString(createdBy);

		json.addKey("firstSeen");
		json.addString(firstSeen);

		json.addKey("lastSeen");
		json.addString(lastSeen);

		json.addKey("blocked");
		json.addString(blocked);

		json.addKey("sessions");
		json.startArray();
		for (var _element in sessions) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("uploads");
		json.addNumber(uploads);

		json.addKey("authenticator");
		json.addString(authenticator);

		json.addKey("passkeys");
		json.startArray();
		for (var _element in passkeys) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("overviewIssued");
		json.addString(overviewIssued);

		json.addKey("overviewOpened");
		json.addString(overviewOpened);
	}

}

///  Issuing a contact their own link to the overview of everything shared with them,
///  <code>&lt;data&gt;/?action=overview-link</code>, see issue #267.
/// 
///  <p>
///  Each issue voids the contact's earlier overview link; <code>withdraw</code> voids it without a
///  new one. Answered by an {@link OverviewLink}.
///  </p>
class OverviewLinkRequest extends _JsonObject {
	///  The id of the contact.
	String contact;

	///  Whether to void the contact's overview link without issuing a new one.
	bool withdraw;

	/// Creates a OverviewLinkRequest.
	OverviewLinkRequest({
			this.contact = "", 
			this.withdraw = false, 
	});

	/// Parses a OverviewLinkRequest from a string source.
	static OverviewLinkRequest? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a OverviewLinkRequest instance from the given reader.
	static OverviewLinkRequest read(JsonReader json) {
		OverviewLinkRequest result = OverviewLinkRequest();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "OverviewLinkRequest";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "contact": {
				contact = json.expectString();
				break;
			}
			case "withdraw": {
				withdraw = json.expectBool();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("contact");
		json.addString(contact);

		json.addKey("withdraw");
		json.addBool(withdraw);
	}

}

///  The answer of <code>?action=overview-link</code>, see {@link OverviewLinkRequest} and issue #267.
class OverviewLink extends _JsonObject {
	///  The contact's new overview link, server-relative (<code>&lt;context&gt;/s/&lt;token&gt;/</code>),
	///  answered exactly once; empty after a withdrawal.
	String url;

	///  The contact as the register now holds them.
	Contact? contact;

	/// Creates a OverviewLink.
	OverviewLink({
			this.url = "", 
			this.contact, 
	});

	/// Parses a OverviewLink from a string source.
	static OverviewLink? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a OverviewLink instance from the given reader.
	static OverviewLink read(JsonReader json) {
		OverviewLink result = OverviewLink();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "OverviewLink";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "url": {
				url = json.expectString();
				break;
			}
			case "contact": {
				contact = json.tryNull() ? null : Contact.read(json);
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("url");
		json.addString(url);

		var _contact = contact;
		if (_contact != null) {
			json.addKey("contact");
			_contact.writeContent(json);
		}
	}

}

///  A passkey of a contact, see issue #204: when it was made and last used, never a key.
class ContactPasskey extends _JsonObject {
	///  The credential id, base64url; what <code>?action=remove-sign-in</code> names.
	String id;

	///  When it was registered, an ISO-8601 instant.
	String created;

	///  When it last signed in, empty while it never did.
	String lastUsed;

	/// Creates a ContactPasskey.
	ContactPasskey({
			this.id = "", 
			this.created = "", 
			this.lastUsed = "", 
	});

	/// Parses a ContactPasskey from a string source.
	static ContactPasskey? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a ContactPasskey instance from the given reader.
	static ContactPasskey read(JsonReader json) {
		ContactPasskey result = ContactPasskey();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "ContactPasskey";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "id": {
				id = json.expectString();
				break;
			}
			case "created": {
				created = json.expectString();
				break;
			}
			case "lastUsed": {
				lastUsed = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("id");
		json.addString(id);

		json.addKey("created");
		json.addString(created);

		json.addKey("lastUsed");
		json.addString(lastUsed);
	}

}

///  A browser a contact is recognised on, see {@link Contact#sessions} and issue #198.
class ContactSession extends _JsonObject {
	///  The id of the session.
	String id;

	///  The id of the share link the session was opened through.
	String link;

	///  When the session began, an ISO-8601 instant.
	String created;

	///  When the session ends, an ISO-8601 instant.
	String expires;

	///  Whether the contact asked to be remembered: 90 days renewed on use, else 24 hours.
	bool remember;

	///  When the session was last used, to the hour.
	String lastUsed;

	///  The label of the link the session was opened through, empty where it has none or is gone (issue #203).
	String linkLabel;

	/// Creates a ContactSession.
	ContactSession({
			this.id = "", 
			this.link = "", 
			this.created = "", 
			this.expires = "", 
			this.remember = false, 
			this.lastUsed = "", 
			this.linkLabel = "", 
	});

	/// Parses a ContactSession from a string source.
	static ContactSession? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a ContactSession instance from the given reader.
	static ContactSession read(JsonReader json) {
		ContactSession result = ContactSession();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "ContactSession";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "id": {
				id = json.expectString();
				break;
			}
			case "link": {
				link = json.expectString();
				break;
			}
			case "created": {
				created = json.expectString();
				break;
			}
			case "expires": {
				expires = json.expectString();
				break;
			}
			case "remember": {
				remember = json.expectBool();
				break;
			}
			case "lastUsed": {
				lastUsed = json.expectString();
				break;
			}
			case "linkLabel": {
				linkLabel = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("id");
		json.addString(id);

		json.addKey("link");
		json.addString(link);

		json.addKey("created");
		json.addString(created);

		json.addKey("expires");
		json.addString(expires);

		json.addKey("remember");
		json.addBool(remember);

		json.addKey("lastUsed");
		json.addString(lastUsed);

		json.addKey("linkLabel");
		json.addString(linkLabel);
	}

}

///  The register of contacts of a space, answered by <code>&lt;data&gt;/?type=contacts</code> (issue #198).
class ContactList extends _JsonObject {
	///  Every contact, in the order they were entered.
	List<Contact> contacts;

	/// Creates a ContactList.
	ContactList({
			this.contacts = const [], 
	});

	/// Parses a ContactList from a string source.
	static ContactList? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a ContactList instance from the given reader.
	static ContactList read(JsonReader json) {
		ContactList result = ContactList();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "ContactList";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "contacts": {
				json.expectArray();
				contacts = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = Contact.read(json);
						if (value != null) {
							contacts.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("contacts");
		json.startArray();
		for (var _element in contacts) {
			_element.writeContent(json);
		}
		json.endArray();
	}

}

///  Sending one recipient of a personal link a fresh link, <code>&lt;folder&gt;/?action=resend</code> (issue #198).
/// 
///  <p>
///  The recipient's earlier link is void from then on, and the answer is a {@link ShareLinkCreated}
///  carrying the one fresh {@link RecipientLink}.
///  </p>
class ShareResend extends _JsonObject {
	///  The id of the share link.
	String link;

	///  The id of the contact to send again to; a recipient of the link.
	String contact;

	/// Creates a ShareResend.
	ShareResend({
			this.link = "", 
			this.contact = "", 
	});

	/// Parses a ShareResend from a string source.
	static ShareResend? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a ShareResend instance from the given reader.
	static ShareResend read(JsonReader json) {
		ShareResend result = ShareResend();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "ShareResend";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "link": {
				link = json.expectString();
				break;
			}
			case "contact": {
				contact = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("link");
		json.addString(link);

		json.addKey("contact");
		json.addString(contact);
	}

}

///  Taking one recipient off an addressed personal link, <code>&lt;folder&gt;/?action=remove-recipient</code>
///  (issue #269).
/// 
///  <p>
///  The recipient's own link and its voided predecessors are from then on tokens this server never
///  issued, and their visits of the link are forgotten; the link stays addressed, the contact stays
///  a contact of the space, and what they uploaded keeps its attribution. Answered with the link as
///  {@link ShareLinkList} lists it.
///  </p>
class RecipientRemove extends _JsonObject {
	///  The id of the share link.
	String link;

	///  The id of the contact to take off it; a recipient of the link.
	String contact;

	/// Creates a RecipientRemove.
	RecipientRemove({
			this.link = "", 
			this.contact = "", 
	});

	/// Parses a RecipientRemove from a string source.
	static RecipientRemove? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a RecipientRemove instance from the given reader.
	static RecipientRemove read(JsonReader json) {
		RecipientRemove result = RecipientRemove();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "RecipientRemove";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "link": {
				link = json.expectString();
				break;
			}
			case "contact": {
				contact = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("link");
		json.addString(link);

		json.addKey("contact");
		json.addString(contact);
	}

}

///  Shutting a contact out of one link, <code>&lt;folder&gt;/?action=shut-out</code>, or out of the
///  whole space, <code>&lt;data&gt;/?action=block-contact</code> (issue #198).
/// 
///  <p>
///  Either ends the matching contact credentials at once; <code>shutOut: false</code> lets the
///  contact in again (and issues nothing: a link to them is sent again with
///  <code>?action=resend</code>).
///  </p>
class ContactShutOut extends _JsonObject {
	///  The id of the share link; ignored by <code>?action=block-contact</code>.
	String link;

	///  The id of the contact.
	String contact;

	///  Whether the contact is shut out, or let in again.
	bool shutOut;

	/// Creates a ContactShutOut.
	ContactShutOut({
			this.link = "", 
			this.contact = "", 
			this.shutOut = false, 
	});

	/// Parses a ContactShutOut from a string source.
	static ContactShutOut? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a ContactShutOut instance from the given reader.
	static ContactShutOut read(JsonReader json) {
		ContactShutOut result = ContactShutOut();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "ContactShutOut";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "link": {
				link = json.expectString();
				break;
			}
			case "contact": {
				contact = json.expectString();
				break;
			}
			case "shutOut": {
				shutOut = json.expectBool();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("link");
		json.addString(link);

		json.addKey("contact");
		json.addString(contact);

		json.addKey("shutOut");
		json.addBool(shutOut);
	}

}

///  Gives a contact another name in the space, <code>&lt;data&gt;/?action=rename-contact</code>
///  (issue #203).
/// 
///  <p>
///  What their uploads are labelled with was copied at the upload and stays. Answered with the
///  {@link Contact}.
///  </p>
class ContactRename extends _JsonObject {
	///  The id of the contact.
	String contact;

	///  The new name; a blank one is refused.
	String name;

	/// Creates a ContactRename.
	ContactRename({
			this.contact = "", 
			this.name = "", 
	});

	/// Parses a ContactRename from a string source.
	static ContactRename? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a ContactRename instance from the given reader.
	static ContactRename read(JsonReader json) {
		ContactRename result = ContactRename();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "ContactRename";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "contact": {
				contact = json.expectString();
				break;
			}
			case "name": {
				name = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("contact");
		json.addString(contact);

		json.addKey("name");
		json.addString(name);
	}

}

///  Ends a browser session of a contact, <code>&lt;data&gt;/?action=end-contact-session</code>
///  (issue #203).
/// 
///  <p>
///  The credential of that session opens nothing from then on; the contact is asked who they are
///  the next time that browser opens a link. Answered with the {@link Contact}.
///  </p>
class ContactSessionEnd extends _JsonObject {
	///  The id of the contact.
	String contact;

	///  The id of the session, see {@link ContactSession#id}; empty ends every session of the contact.
	String session;

	/// Creates a ContactSessionEnd.
	ContactSessionEnd({
			this.contact = "", 
			this.session = "", 
	});

	/// Parses a ContactSessionEnd from a string source.
	static ContactSessionEnd? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a ContactSessionEnd instance from the given reader.
	static ContactSessionEnd read(JsonReader json) {
		ContactSessionEnd result = ContactSessionEnd();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "ContactSessionEnd";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "contact": {
				contact = json.expectString();
				break;
			}
			case "session": {
				session = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("contact");
		json.addString(contact);

		json.addKey("session");
		json.addString(session);
	}

}

///  Deletes a contact from the space, <code>&lt;data&gt;/?action=delete-contact</code> (issue
///  #203).
/// 
///  <p>
///  Deleting deletes: the contact's name, addresses and sessions go from the register, their own
///  links of every personal link become tokens nobody issued, and the links they were sent stay
///  closed to everybody else. What they uploaded keeps the name that was copied onto it at the
///  upload. Answered with the {@link Contact} as it was.
///  </p>
class ContactDelete extends _JsonObject {
	///  The id of the contact.
	String contact;

	/// Creates a ContactDelete.
	ContactDelete({
			this.contact = "", 
	});

	/// Parses a ContactDelete from a string source.
	static ContactDelete? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a ContactDelete instance from the given reader.
	static ContactDelete read(JsonReader json) {
		ContactDelete result = ContactDelete();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "ContactDelete";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "contact": {
				contact = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("contact");
		json.addString(contact);
	}

}

///  What <code>&lt;data&gt;/?action=end-other-sessions</code> did, asked by a contact in a session
///  of a personal link (issue #203): their other browsers are signed out.
class OtherSessionsEnded extends _JsonObject {
	///  How many sessions were ended.
	int ended;

	/// Creates a OtherSessionsEnded.
	OtherSessionsEnded({
			this.ended = 0, 
	});

	/// Parses a OtherSessionsEnded from a string source.
	static OtherSessionsEnded? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a OtherSessionsEnded instance from the given reader.
	static OtherSessionsEnded read(JsonReader json) {
		OtherSessionsEnded result = OtherSessionsEnded();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "OtherSessionsEnded";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "ended": {
				ended = json.expectInt();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("ended");
		json.addNumber(ended);
	}

}

///  The first open of a recipient's own link, <code>&lt;data&gt;/?action=identify</code> (issue #198).
/// 
///  <p>
///  Sent with the recipient's token as the bearer: the link identifies the recipient once, and the
///  answer is a {@link ContactCredential} that recognises them from then on.
///  </p>
class ContactIdentify extends _JsonObject {
	///  Whether to remember this browser: 90 days renewed on use, else 24 hours.
	bool remember;

	///  The name the contact wants to be greeted by; empty keeps what the space calls them.
	String displayName;

	/// Creates a ContactIdentify.
	ContactIdentify({
			this.remember = false, 
			this.displayName = "", 
	});

	/// Parses a ContactIdentify from a string source.
	static ContactIdentify? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a ContactIdentify instance from the given reader.
	static ContactIdentify read(JsonReader json) {
		ContactIdentify result = ContactIdentify();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "ContactIdentify";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "remember": {
				remember = json.expectBool();
				break;
			}
			case "displayName": {
				displayName = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("remember");
		json.addBool(remember);

		json.addKey("displayName");
		json.addString(displayName);
	}

}

///  A contact credential, answered once by <code>?action=identify</code> (issue #198).
/// 
///  <p>
///  Sent beside the link's token as the header <code>X-VAlbum-Contact: &lt;credential&gt;</code> on
///  every request of a personal link's session, and never as a bearer: it opens no endpoint by
///  itself, only the personal links of its space that admit the contact.
///  </p>
class ContactCredential extends _JsonObject {
	///  The credential, answered exactly once and stored only as a hash.
	String credential;

	///  When it ends, an ISO-8601 instant; renewed on use where {@link #remember} holds.
	String expires;

	///  Whether it is remembered for 90 days.
	bool remember;

	///  The contact it identifies.
	ContactInfo? contact;

	///  Set where the proof named a member rather than a contact (issue #233): the browser is signed
	///  in as that member &mdash; a new device, exactly as redeeming a code adds one &mdash; and
	///  {@link #credential} is empty. One identity: a member's address, authenticator app or passkey
	///  never creates or identifies a contact, on any link. The app stores the token as a code
	///  redemption stores it and continues as the member.
	PairResponse? member;

	/// Creates a ContactCredential.
	ContactCredential({
			this.credential = "", 
			this.expires = "", 
			this.remember = false, 
			this.contact, 
			this.member, 
	});

	/// Parses a ContactCredential from a string source.
	static ContactCredential? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a ContactCredential instance from the given reader.
	static ContactCredential read(JsonReader json) {
		ContactCredential result = ContactCredential();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "ContactCredential";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "credential": {
				credential = json.expectString();
				break;
			}
			case "expires": {
				expires = json.expectString();
				break;
			}
			case "remember": {
				remember = json.expectBool();
				break;
			}
			case "contact": {
				contact = json.tryNull() ? null : ContactInfo.read(json);
				break;
			}
			case "member": {
				member = json.tryNull() ? null : PairResponse.read(json);
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("credential");
		json.addString(credential);

		json.addKey("expires");
		json.addString(expires);

		json.addKey("remember");
		json.addBool(remember);

		var _contact = contact;
		if (_contact != null) {
			json.addKey("contact");
			_contact.writeContent(json);
		}

		var _member = member;
		if (_member != null) {
			json.addKey("member");
			_member.writeContent(json);
		}
	}

}

///  The refusal of a personal link to a caller the server does not recognise (issue #198).
/// 
///  <p>
///  Carried by the {@link ErrorInfo#identify} of the <code>401</code> answered on every endpoint,
///  <code>?type=auth</code> included, and never with the album. {@link #firstOpen} says that the presented token is a recipient's own link
///  that was never opened: <code>?action=identify</code> accepts it. Otherwise the caller proves an
///  address by one of the {@link #methods} (a mailed code, issue #199); where there is none, what is
///  left is "ask the sharer to send the link again".
///  </p>
class IdentifyRequired extends _JsonObject {
	///  Whether the token is a recipient's own link that has not been opened yet.
	bool firstOpen;

	///  Whose own link the token is, <code>null</code> for the link's own token.
	ContactInfo? contact;

	///  The contact's addresses, masked (<code>p•••@gmx.de</code>); empty for a first open.
	List<MaskedAddress> addresses;

	///  The ways the server can prove an address here (issue #199): <code>mail-code</code> where the
	///  server can mail a code and either the link is open, the contact has an e-mail address, or the
	///  token is an addressed link's own (the <code>group</code> link of issue #211);
	///  <code>oidc:&lt;provider&gt;</code> (issue #200) per configured provider of OpenID Connect where
	///  the link is open, the contact has an e-mail address, or the token is an addressed link's own
	///  (whose sign-in must name one of its recipients); empty for a first open, which needs no proof.
	List<ProofMethod> methods;

	///  Retired, always empty: the label of a link is private to its maker and never told to its
	///  visitors. Kept for the wire compatibility of older apps; see {@link #title}.
	String label;

	///  The title of the shared album or folder, by the rule of the link's card (issue #104): its
	///  title, else its folder name; empty where the shared folder is gone.
	String title;

	///  The member who shared the link, for "… will see your name with the photos you add".
	String sharedBy;

	///  Whether the token is the own token of an addressed link, the <em>group link</em> of issue #211:
	///  whoever opens it proves an e-mail address saved with one of the link's recipients (by a mailed
	///  code typed in, or through a provider of <code>methods</code>) and is that recipient from then on.
	///  <code>addresses</code> stays empty here, because naming them would reveal the group.
	bool group;

	///  Whether it is the overview of everything shared with the caller that asks who they are, not a
	///  link, see issue #267: {@link #title} and {@link #sharedBy} are empty. With a {@link #contact}
	///  it is that contact's own overview link; without one, whoever proves an address, a passkey or
	///  an authenticator app of a contact of the space (or of a member, who is signed in as such).
	bool shared;

	/// Creates a IdentifyRequired.
	IdentifyRequired({
			this.firstOpen = false, 
			this.contact, 
			this.addresses = const [], 
			this.methods = const [], 
			this.label = "", 
			this.title = "", 
			this.sharedBy = "", 
			this.group = false, 
			this.shared = false, 
	});

	/// Parses a IdentifyRequired from a string source.
	static IdentifyRequired? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a IdentifyRequired instance from the given reader.
	static IdentifyRequired read(JsonReader json) {
		IdentifyRequired result = IdentifyRequired();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "IdentifyRequired";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "firstOpen": {
				firstOpen = json.expectBool();
				break;
			}
			case "contact": {
				contact = json.tryNull() ? null : ContactInfo.read(json);
				break;
			}
			case "addresses": {
				json.expectArray();
				addresses = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = MaskedAddress.read(json);
						if (value != null) {
							addresses.add(value);
						}
					}
				}
				break;
			}
			case "methods": {
				json.expectArray();
				methods = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = ProofMethod.read(json);
						if (value != null) {
							methods.add(value);
						}
					}
				}
				break;
			}
			case "label": {
				label = json.expectString();
				break;
			}
			case "title": {
				title = json.expectString();
				break;
			}
			case "sharedBy": {
				sharedBy = json.expectString();
				break;
			}
			case "group": {
				group = json.expectBool();
				break;
			}
			case "shared": {
				shared = json.expectBool();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("firstOpen");
		json.addBool(firstOpen);

		var _contact = contact;
		if (_contact != null) {
			json.addKey("contact");
			_contact.writeContent(json);
		}

		json.addKey("addresses");
		json.startArray();
		for (var _element in addresses) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("methods");
		json.startArray();
		for (var _element in methods) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("label");
		json.addString(label);

		json.addKey("title");
		json.addString(title);

		json.addKey("sharedBy");
		json.addString(sharedBy);

		json.addKey("group");
		json.addBool(group);

		json.addKey("shared");
		json.addBool(shared);
	}

}

///  A masked address of a contact, see {@link IdentifyRequired#addresses}.
class MaskedAddress extends _JsonObject {
	///  E-mail or phone.
	AddressKind kind;

	///  The address with most of it masked.
	String masked;

	/// Creates a MaskedAddress.
	MaskedAddress({
			this.kind = AddressKind.email, 
			this.masked = "", 
	});

	/// Parses a MaskedAddress from a string source.
	static MaskedAddress? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a MaskedAddress instance from the given reader.
	static MaskedAddress read(JsonReader json) {
		MaskedAddress result = MaskedAddress();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "MaskedAddress";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "kind": {
				kind = readAddressKind(json);
				break;
			}
			case "masked": {
				masked = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("kind");
		writeAddressKind(json, kind);

		json.addKey("masked");
		json.addString(masked);
	}

}

///  A way to prove an address, see {@link IdentifyRequired#methods}: <code>mail-code</code> (issue #199), <code>oidc:google</code>, …
class ProofMethod extends _JsonObject {
	///  The name of the method: <code>mail-code</code> (issue #199), or <code>oidc:&lt;provider&gt;</code>
	///  for a sign-in through OpenID Connect (issue #200), whose provider id is what
	///  {@link OidcStart#provider} names, or <code>totp</code> for a code of an authenticator app
	///  (issue #208) and <code>passkey</code> for a passkey (issue #204), each named only where a
	///  contact the link may let in set one up.
	String name;

	///  What to call the method on a button, for a provider of OpenID Connect its name as the server's
	///  configuration spells it ("Google"); empty for <code>mail-code</code>. Plain text: a page that
	///  shows it escapes it like any other text.
	String label;

	/// Creates a ProofMethod.
	ProofMethod({
			this.name = "", 
			this.label = "", 
	});

	/// Parses a ProofMethod from a string source.
	static ProofMethod? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a ProofMethod instance from the given reader.
	static ProofMethod read(JsonReader json) {
		ProofMethod result = ProofMethod();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "ProofMethod";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "name": {
				name = json.expectString();
				break;
			}
			case "label": {
				label = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("name");
		json.addString(name);

		json.addKey("label");
		json.addString(label);
	}

}

///  Starting a sign-in through OpenID Connect on a personal share link,
///  <code>&lt;data&gt;/?action=oidc-start</code> (issue #200).
/// 
///  <p>
///  Sent like <code>?action=prove-email</code>, with the link's token as the bearer (and a recognised
///  contact's credential beside it, who adds an address). The answer is an {@link OidcStarted}: the
///  page navigates to its {@link OidcStarted#url}, the provider sends the browser back through the
///  server's one callback <code>&lt;context&gt;/oidc/callback</code>, and that lands on the link again
///  as <code>&lt;link base&gt;#oidc=&lt;code&gt;</code>, which <code>?action=oidc-exchange</code>
///  turns into the {@link ContactCredential} a mailed code would have given.
///  </p>
class OidcStart extends _JsonObject {
	///  The id of the provider, as the <code>oidc:&lt;id&gt;</code> of a {@link ProofMethod} names it.
	String provider;

	///  Whether to remember this browser: 90 days renewed on use, else 24 hours.
	bool remember;

	///  The name the contact wants to be greeted by; empty takes the name the provider knows them by.
	///  Ignored where the caller is recognised already.
	String displayName;

	/// Creates a OidcStart.
	OidcStart({
			this.provider = "", 
			this.remember = false, 
			this.displayName = "", 
	});

	/// Parses a OidcStart from a string source.
	static OidcStart? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a OidcStart instance from the given reader.
	static OidcStart read(JsonReader json) {
		OidcStart result = OidcStart();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "OidcStart";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "provider": {
				provider = json.expectString();
				break;
			}
			case "remember": {
				remember = json.expectBool();
				break;
			}
			case "displayName": {
				displayName = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("provider");
		json.addString(provider);

		json.addKey("remember");
		json.addBool(remember);

		json.addKey("displayName");
		json.addString(displayName);
	}

}

///  A sign-in through OpenID Connect was started, the answer of <code>?action=oidc-start</code> (issue #200).
class OidcStarted extends _JsonObject {
	///  The provider's address to navigate the browser to.
	String url;

	///  The secret that ties the sign-in to whoever started it: kept by the page (in its session
	///  storage, across the provider's pages) and sent with {@link OidcExchange#binding}. A sign-in
	///  finished in a browser that did not start it ends in nothing.
	String binding;

	///  Until when the sign-in may be finished, an ISO-8601 instant.
	String expires;

	///  The page the browser comes back to, <code>#oidc=&lt;code&gt;</code> appended (issue #233):
	///  spelled from <code>VALBUM_PUBLIC_URL</code>. A page whose own address has another origin cannot
	///  finish the sign-in &mdash; what it kept for the return lies in its own storage &mdash; and
	///  says so before it leaves rather than after.
	String returnUrl;

	/// Creates a OidcStarted.
	OidcStarted({
			this.url = "", 
			this.binding = "", 
			this.expires = "", 
			this.returnUrl = "", 
	});

	/// Parses a OidcStarted from a string source.
	static OidcStarted? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a OidcStarted instance from the given reader.
	static OidcStarted read(JsonReader json) {
		OidcStarted result = OidcStarted();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "OidcStarted";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "url": {
				url = json.expectString();
				break;
			}
			case "binding": {
				binding = json.expectString();
				break;
			}
			case "expires": {
				expires = json.expectString();
				break;
			}
			case "returnUrl": {
				returnUrl = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("url");
		json.addString(url);

		json.addKey("binding");
		json.addString(binding);

		json.addKey("expires");
		json.addString(expires);

		json.addKey("returnUrl");
		json.addString(returnUrl);
	}

}

///  Finishing a sign-in through OpenID Connect, <code>&lt;data&gt;/?action=oidc-exchange</code>
///  (issue #200).
/// 
///  <p>
///  Sent on the same link as {@link OidcStart}, with the code the callback put behind
///  <code>#oidc=</code> on the link's address. The code works once and for a few minutes only, and
///  only on the link and in the space it was started on. The answer is a {@link ContactCredential},
///  exactly as <code>?action=verify-email</code> answers it, or the refusal of the sign-in
///  ("this link was shared with someone else", "the provider has not confirmed this address").
///  </p>
class OidcExchange extends _JsonObject {
	///  The code from <code>#oidc=</code>.
	String code;

	///  The {@link OidcStarted#binding} of the start.
	String binding;

	///  The name of this browser as a member's device, where the proof names a member and signs them
	///  in (issue #233, see {@link ContactCredential#member}); empty for "Unnamed device".
	String deviceName;

	/// Creates a OidcExchange.
	OidcExchange({
			this.code = "", 
			this.binding = "", 
			this.deviceName = "", 
	});

	/// Parses a OidcExchange from a string source.
	static OidcExchange? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a OidcExchange instance from the given reader.
	static OidcExchange read(JsonReader json) {
		OidcExchange result = OidcExchange();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "OidcExchange";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "code": {
				code = json.expectString();
				break;
			}
			case "binding": {
				binding = json.expectString();
				break;
			}
			case "deviceName": {
				deviceName = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("code");
		json.addString(code);

		json.addKey("binding");
		json.addString(binding);

		json.addKey("deviceName");
		json.addString(deviceName);
	}

}

///  Asking for a code that proves an e-mail address, <code>&lt;data&gt;/?action=prove-email</code> (issue #199).
/// 
///  <p>
///  Sent on a personal share link. With a recipient's own link that was opened before, the address is
///  one the space saved with that contact and the request names only which: the masked form
///  {@link IdentifyRequired#addresses} showed, or its position there in {@link #choice}; a typed
///  address is refused. On an open personal link, and for a contact who is already recognised and
///  adds an address, it is any address. On the group link (the own token of an addressed link, issue
///  #211) it is a typed address too, and a code is mailed only where the space saved it with one of
///  the link's recipients &mdash; the answer is the same either way. The answer is an {@link EmailProofSent},
///  the same whether the address is known to the space or not.
///  </p>
class EmailProof extends _JsonObject {
	///  The address, or on a recipient's own link the masked form of one of the contact's addresses.
	String address;

	///  On a recipient's own link, the position of the address in {@link IdentifyRequired#addresses},
	///  counted from <code>1</code>; <code>0</code> where {@link #address} names it.
	int choice;

	/// Creates a EmailProof.
	EmailProof({
			this.address = "", 
			this.choice = 0, 
	});

	/// Parses a EmailProof from a string source.
	static EmailProof? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a EmailProof instance from the given reader.
	static EmailProof read(JsonReader json) {
		EmailProof result = EmailProof();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "EmailProof";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "address": {
				address = json.expectString();
				break;
			}
			case "choice": {
				choice = json.expectInt();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("address");
		json.addString(address);

		json.addKey("choice");
		json.addNumber(choice);
	}

}

///  A code was mailed, the answer of <code>?action=prove-email</code> (issue #199).
class EmailProofSent extends _JsonObject {
	///  The address the code went to, masked.
	String address;

	///  When the code runs out, an ISO-8601 instant.
	String expires;

	///  How many attempts the code allows.
	int attempts;

	/// Creates a EmailProofSent.
	EmailProofSent({
			this.address = "", 
			this.expires = "", 
			this.attempts = 0, 
	});

	/// Parses a EmailProofSent from a string source.
	static EmailProofSent? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a EmailProofSent instance from the given reader.
	static EmailProofSent read(JsonReader json) {
		EmailProofSent result = EmailProofSent();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "EmailProofSent";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "address": {
				address = json.expectString();
				break;
			}
			case "expires": {
				expires = json.expectString();
				break;
			}
			case "attempts": {
				attempts = json.expectInt();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("address");
		json.addString(address);

		json.addKey("expires");
		json.addString(expires);

		json.addKey("attempts");
		json.addNumber(attempts);
	}

}

///  Proving an e-mail address with the mailed code, <code>&lt;data&gt;/?action=verify-email</code> (issue #199).
/// 
///  <p>
///  Names the address exactly as {@link EmailProof} did and carries the code. Success marks the
///  address proven and answers a {@link ContactCredential}: for a visitor not yet recognised a fresh
///  credential (on an open personal link the contact holding the address, or a new one); for a
///  contact who is recognised already the address is added to them and the credential they hold
///  stays, so the answer's {@link ContactCredential#credential} is empty.
///  </p>
class EmailVerify extends _JsonObject {
	///  The address, as {@link EmailProof#address} named it.
	String address;

	///  The position of the address, as {@link EmailProof#choice} named it.
	int choice;

	///  The six digits of the mail.
	String code;

	///  Whether to remember this browser: 90 days renewed on use, else 24 hours.
	bool remember;

	///  The name the contact wants to be greeted by; empty keeps what they had. A visitor of an open
	///  link who is nobody yet is entered under it (else under the address); ignored where the caller
	///  is recognised already.
	String displayName;

	///  The name of this browser as a member's device, where the proof names a member and signs them
	///  in (issue #233, see {@link ContactCredential#member}); empty for "Unnamed device".
	String deviceName;

	/// Creates a EmailVerify.
	EmailVerify({
			this.address = "", 
			this.choice = 0, 
			this.code = "", 
			this.remember = false, 
			this.displayName = "", 
			this.deviceName = "", 
	});

	/// Parses a EmailVerify from a string source.
	static EmailVerify? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a EmailVerify instance from the given reader.
	static EmailVerify read(JsonReader json) {
		EmailVerify result = EmailVerify();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "EmailVerify";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "address": {
				address = json.expectString();
				break;
			}
			case "choice": {
				choice = json.expectInt();
				break;
			}
			case "code": {
				code = json.expectString();
				break;
			}
			case "remember": {
				remember = json.expectBool();
				break;
			}
			case "displayName": {
				displayName = json.expectString();
				break;
			}
			case "deviceName": {
				deviceName = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("address");
		json.addString(address);

		json.addKey("choice");
		json.addNumber(choice);

		json.addKey("code");
		json.addString(code);

		json.addKey("remember");
		json.addBool(remember);

		json.addKey("displayName");
		json.addString(displayName);

		json.addKey("deviceName");
		json.addString(deviceName);
	}

}

///  Setting up an authenticator app, the answer of <code>&lt;data&gt;/?action=totp-setup</code> (issue
///  #208).
/// 
///  <p>
///  Asked by a contact in a session of a personal link. The secret is pending until
///  <code>?action=totp-confirm</code> receives one code of it: a secret that never reached an app
///  signs nobody in. The app offers the same secret three ways: the {@link #uri} as a link that opens
///  the authenticator on the same phone, the {@link #secret} to type ("Enter a setup key"), and on a
///  computer the QR code of the {@link #uri}.
///  </p>
class TotpSetup extends _JsonObject {
	///  The secret, Base32 without padding (160 bits, 32 characters).
	String secret;

	///  The <code>otpauth://totp/&lt;issuer&gt;:&lt;account&gt;?secret=…&amp;issuer=…</code> address
	///  of the secret, with the defaults spelled out: SHA-1, six digits, thirty seconds.
	String uri;

	///  The name the app files the entry under: the space's.
	String issuer;

	///  The name of the entry within the issuer: the contact's.
	String account;

	/// Creates a TotpSetup.
	TotpSetup({
			this.secret = "", 
			this.uri = "", 
			this.issuer = "", 
			this.account = "", 
	});

	/// Parses a TotpSetup from a string source.
	static TotpSetup? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a TotpSetup instance from the given reader.
	static TotpSetup read(JsonReader json) {
		TotpSetup result = TotpSetup();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "TotpSetup";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "secret": {
				secret = json.expectString();
				break;
			}
			case "uri": {
				uri = json.expectString();
				break;
			}
			case "issuer": {
				issuer = json.expectString();
				break;
			}
			case "account": {
				account = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("secret");
		json.addString(secret);

		json.addKey("uri");
		json.addString(uri);

		json.addKey("issuer");
		json.addString(issuer);

		json.addKey("account");
		json.addString(account);
	}

}

///  A code from an authenticator app (issue #208): <code>&lt;data&gt;/?action=totp-confirm</code>
///  confirms an app being set up, <code>&lt;data&gt;/?action=totp-verify</code> signs a contact in on
///  a personal link and answers a {@link ContactCredential}.
class TotpCode extends _JsonObject {
	///  The six digits the app shows.
	String code;

	///  On an open personal link and on the group link of issue #211, which name nobody: the e-mail
	///  address saved with the contact the code is to sign in. Ignored on a recipient's own link.
	String address;

	///  Whether to remember this browser: 90 days renewed on use, else 24 hours.
	bool remember;

	///  The name the contact wants to be greeted by; empty keeps what they had.
	String displayName;

	///  The name of this browser as a member's device, where the proof names a member and signs them
	///  in (issue #233, see {@link ContactCredential#member}); empty for "Unnamed device".
	String deviceName;

	/// Creates a TotpCode.
	TotpCode({
			this.code = "", 
			this.address = "", 
			this.remember = false, 
			this.displayName = "", 
			this.deviceName = "", 
	});

	/// Parses a TotpCode from a string source.
	static TotpCode? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a TotpCode instance from the given reader.
	static TotpCode read(JsonReader json) {
		TotpCode result = TotpCode();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "TotpCode";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "code": {
				code = json.expectString();
				break;
			}
			case "address": {
				address = json.expectString();
				break;
			}
			case "remember": {
				remember = json.expectBool();
				break;
			}
			case "displayName": {
				displayName = json.expectString();
				break;
			}
			case "deviceName": {
				deviceName = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("code");
		json.addString(code);

		json.addKey("address");
		json.addString(address);

		json.addKey("remember");
		json.addBool(remember);

		json.addKey("displayName");
		json.addString(displayName);

		json.addKey("deviceName");
		json.addString(deviceName);
	}

}

///  Removing a way a contact is recognised (issue #208): by the contact themself at
///  <code>&lt;data&gt;/?action=remove-sign-in</code>, answered with their {@link ContactSignIns}, or by
///  a member who manages the contacts at <code>&lt;data&gt;/?action=remove-contact-sign-in</code>,
///  answered with the {@link Contact}.
class SignInRemove extends _JsonObject {
	///  The id of the contact; ignored where the contact removes their own.
	String contact;

	///  The name of the user whose way to sign in the administrator removes, at
	///  <code>?action=remove-user-sign-in</code> (issue #233); ignored everywhere else.
	String user;

	///  <code>totp</code> for the authenticator app, <code>passkey</code> for a passkey (issue #204),
	///  <code>email</code> for a member's proven e-mail address (issue #233).
	String method;

	///  Which one of several: the {@link ContactPasskey#id} of a passkey, the address of an
	///  <code>email</code>; empty for the authenticator app.
	String id;

	/// Creates a SignInRemove.
	SignInRemove({
			this.contact = "", 
			this.user = "", 
			this.method = "", 
			this.id = "", 
	});

	/// Parses a SignInRemove from a string source.
	static SignInRemove? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a SignInRemove instance from the given reader.
	static SignInRemove read(JsonReader json) {
		SignInRemove result = SignInRemove();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "SignInRemove";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "contact": {
				contact = json.expectString();
				break;
			}
			case "user": {
				user = json.expectString();
				break;
			}
			case "method": {
				method = json.expectString();
				break;
			}
			case "id": {
				id = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("contact");
		json.addString(contact);

		json.addKey("user");
		json.addString(user);

		json.addKey("method");
		json.addString(method);

		json.addKey("id");
		json.addString(id);
	}

}

///  An invitation: a single-use token that creates a user, see issue #52.
/// 
///  <p>
///  Sent to <code>&lt;data&gt;/?action=invite</code> to create one, where only {@link #role},
///  {@link #expires} and {@link #note} are read and everything else is answered by the server;
///  answered by <code>&lt;data&gt;/?type=invitations</code> and used to name the invitation to
///  withdraw at <code>&lt;data&gt;/?action=uninvite</code>, which reads nothing but the {@link #id}.
///  </p>
/// 
///  <p>
///  The token is never part of this message: it is answered exactly once, in an
///  {@link InvitationCreated}, and the server stores nothing but its hash.
///  </p>
class Invitation extends _JsonObject {
	///  The short id of the invitation; answered by the server, and what names it in a request.
	String id;

	///  The role the accepting user is created with: <code>member</code> or <code>guest</code>.
	/// 
	///  <p>
	///  Never <code>admin</code>: the library has exactly one owner and nobody is invited into that
	///  seat. An empty role is read as <code>member</code>.
	///  </p>
	String role;

	///  Which privacy levels the accepting user may see: <code>public</code>,
	///  <code>nonPrivate</code> or <code>all</code> (issue #82).
	/// 
	///  <p>
	///  Empty means what the role implies. Never above the inviter's own clearance; stored with the
	///  created user and enforced by issue #83.
	///  </p>
	String clearance;

	///  Whether the accepting user may create share links (issue #82).
	bool mayShare;

	///  A note the inviter wrote for themselves, shown wherever the invitation is listed; may be empty.
	String note;

	///  Whom this invitation was meant for, the inviter's own memento (issue #89).
	/// 
	///  <p>
	///  Optional and free text: "Grandma", "Bob from the choir" &mdash; what the inviter needs in
	///  order to tell one open invitation from another weeks later, and what the users list keeps
	///  beside the name once the person has chosen one. It is stored on the pending user the
	///  invitation creates, not on a store of its own.
	///  </p>
	String recipient;

	///  When the invitation expires, an ISO-8601 instant.
	/// 
	///  <p>
	///  Empty in a request means "in seven days"; the answer always carries the instant the server
	///  settled on, so an invitation never lives forever.
	///  </p>
	String expires;

	///  The name of the user who issued the invitation; answered by the server.
	String invitedBy;

	///  When the invitation was issued, an ISO-8601 instant; answered by the server.
	String created;

	///  When the invitation was accepted, an ISO-8601 instant; empty while it is unused.
	String used;

	///  The name of the user the invitation created, empty while it is unused.
	String usedBy;

	///  When the invitation was withdrawn, an ISO-8601 instant; empty while it stands.
	String revoked;

	/// Creates a Invitation.
	Invitation({
			this.id = "", 
			this.role = "", 
			this.clearance = "", 
			this.mayShare = false, 
			this.note = "", 
			this.recipient = "", 
			this.expires = "", 
			this.invitedBy = "", 
			this.created = "", 
			this.used = "", 
			this.usedBy = "", 
			this.revoked = "", 
	});

	/// Parses a Invitation from a string source.
	static Invitation? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a Invitation instance from the given reader.
	static Invitation read(JsonReader json) {
		Invitation result = Invitation();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "Invitation";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "id": {
				id = json.expectString();
				break;
			}
			case "role": {
				role = json.expectString();
				break;
			}
			case "clearance": {
				clearance = json.expectString();
				break;
			}
			case "mayShare": {
				mayShare = json.expectBool();
				break;
			}
			case "note": {
				note = json.expectString();
				break;
			}
			case "recipient": {
				recipient = json.expectString();
				break;
			}
			case "expires": {
				expires = json.expectString();
				break;
			}
			case "invitedBy": {
				invitedBy = json.expectString();
				break;
			}
			case "created": {
				created = json.expectString();
				break;
			}
			case "used": {
				used = json.expectString();
				break;
			}
			case "usedBy": {
				usedBy = json.expectString();
				break;
			}
			case "revoked": {
				revoked = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("id");
		json.addString(id);

		json.addKey("role");
		json.addString(role);

		json.addKey("clearance");
		json.addString(clearance);

		json.addKey("mayShare");
		json.addBool(mayShare);

		json.addKey("note");
		json.addString(note);

		json.addKey("recipient");
		json.addString(recipient);

		json.addKey("expires");
		json.addString(expires);

		json.addKey("invitedBy");
		json.addString(invitedBy);

		json.addKey("created");
		json.addString(created);

		json.addKey("used");
		json.addString(used);

		json.addKey("usedBy");
		json.addString(usedBy);

		json.addKey("revoked");
		json.addString(revoked);
	}

}

///  The answer to <code>&lt;data&gt;/?action=invite</code>: the new invitation, with its token.
/// 
///  <p>
///  The one and only time the {@link #token} is answered; the server keeps its hash and can never
///  show it again. A lost invitation is withdrawn and issued anew.
///  </p>
class InvitationCreated extends _JsonObject {
	///  The invitation that was issued, as {@link InvitationList} lists it.
	Invitation? invitation;

	///  The token to accept the invitation with, answered exactly once and never stored.
	String token;

	///  The invitation's path on this server: <code>&lt;context&gt;/i/&lt;token&gt;/</code>.
	String url;

	/// Creates a InvitationCreated.
	InvitationCreated({
			this.invitation, 
			this.token = "", 
			this.url = "", 
	});

	/// Parses a InvitationCreated from a string source.
	static InvitationCreated? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a InvitationCreated instance from the given reader.
	static InvitationCreated read(JsonReader json) {
		InvitationCreated result = InvitationCreated();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "InvitationCreated";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "invitation": {
				invitation = json.tryNull() ? null : Invitation.read(json);
				break;
			}
			case "token": {
				token = json.expectString();
				break;
			}
			case "url": {
				url = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		var _invitation = invitation;
		if (_invitation != null) {
			json.addKey("invitation");
			_invitation.writeContent(json);
		}

		json.addKey("token");
		json.addString(token);

		json.addKey("url");
		json.addString(url);
	}

}

///  The invitations of this server, answered by <code>&lt;data&gt;/?type=invitations</code>.
/// 
///  <p>
///  The admin is answered every invitation, a member the ones they issued themselves; a guest and an
///  anonymous caller are answered none at all. No answer ever carries a token.
///  </p>
class InvitationList extends _JsonObject {
	///  The invitations, newest last, in the order they were issued.
	List<Invitation> invitations;

	/// Creates a InvitationList.
	InvitationList({
			this.invitations = const [], 
	});

	/// Parses a InvitationList from a string source.
	static InvitationList? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a InvitationList instance from the given reader.
	static InvitationList read(JsonReader json) {
		InvitationList result = InvitationList();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "InvitationList";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "invitations": {
				json.expectArray();
				invitations = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = Invitation.read(json);
						if (value != null) {
							invitations.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("invitations");
		json.startArray();
		for (var _element in invitations) {
			_element.writeContent(json);
		}
		json.endArray();
	}

}

///  The invitation the caller presented, see {@link AuthInfo#invitation} and issue #52.
/// 
///  <p>
///  What the app needs to say "you were invited by alice as a member" before it asks for a name. An
///  invitation token is no login: it says what would be created if it were accepted, and nothing
///  more.
///  </p>
class InvitationInfo extends _JsonObject {
	///  The role the accepting user would be created with: <code>member</code> or <code>guest</code>.
	String role;

	///  The name of the user who issued the invitation.
	String invitedBy;

	///  The note the inviter wrote, empty if they wrote none.
	String note;

	///  When the invitation expires, an ISO-8601 instant.
	String expires;

	///  Whom the inviter wrote this invitation for, empty if they wrote nobody (issue #89).
	/// 
	///  <p>
	///  The inviter's memento, see {@link Invitation#recipient}. The application does not show it
	///  to the person who opened the link &mdash; it is a note the inviter made to themselves, not
	///  a greeting &mdash; and it travels only so that a client that wants to greet by name could.
	///  </p>
	String recipient;

	/// Creates a InvitationInfo.
	InvitationInfo({
			this.role = "", 
			this.invitedBy = "", 
			this.note = "", 
			this.expires = "", 
			this.recipient = "", 
	});

	/// Parses a InvitationInfo from a string source.
	static InvitationInfo? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a InvitationInfo instance from the given reader.
	static InvitationInfo read(JsonReader json) {
		InvitationInfo result = InvitationInfo();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "InvitationInfo";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "role": {
				role = json.expectString();
				break;
			}
			case "invitedBy": {
				invitedBy = json.expectString();
				break;
			}
			case "note": {
				note = json.expectString();
				break;
			}
			case "expires": {
				expires = json.expectString();
				break;
			}
			case "recipient": {
				recipient = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("role");
		json.addString(role);

		json.addKey("invitedBy");
		json.addString(invitedBy);

		json.addKey("note");
		json.addString(note);

		json.addKey("expires");
		json.addString(expires);

		json.addKey("recipient");
		json.addString(recipient);
	}

}

///  Somebody the photographs of this space are of, see issue #125.
/// 
///  <p>
///  The register lives per space in <code>.valbum/people.json</code> and is the only place a person
///  is named: a {@link FaceTag} carries an {@link #id} and never a name, so renaming a person is one
///  write and merging two is one write, whatever either of them is tagged in.
///  </p>
class Person extends _JsonObject {
	///  The identifier of this person, unique within the space and never reused.
	/// 
	///  <p>
	///  Sixteen random bytes, Base64url without padding &mdash; opaque, and deliberately not derived
	///  from the name, which is editable. A person that was merged into another one keeps their id as
	///  an alias of the surviving one, so an id that was ever handed out goes on resolving, see
	///  {@link #aliases}.
	///  </p>
	String id;

	///  The canonical name of this person; editable, and unique within the space ignoring case.
	/// 
	///  <p>
	///  The full name, the one a person is <em>identified</em> by &mdash; it is what
	///  {@link UserEntry#personName} answers and what a chooser shows beside the
	///  {@link #nickname}. What is written under a face in an album is {@link #nickname} where there
	///  is one and this otherwise, see issue #146.
	///  </p>
	String name;

	///  What to call this person on a photograph, empty where they are called by their
	///  {@link #name} (issue #146).
	/// 
	///  <p>
	///  Typed with the {@link #name} in one field &mdash; <code>Berta M&uuml;ller (Tante
	///  Berta)</code> &mdash; and split by the server, which is the one place the convention lives
	///  (<code>PeopleStore.parseName</code>); <code>?action=create-person</code> and
	///  <code>?action=rename-person</code> therefore go on carrying one string.
	///  </p>
	/// 
	///  <p>
	///  Unlike the {@link #name} a nickname need <b>not</b> be unique &mdash; two grandmothers are
	///  both &quot;Oma&quot; &mdash; so a client that shows two such people side by side names them
	///  by both.
	///  </p>
	String nickname;

	///  The face to show this person by, <code>null</code> while nobody chose one (issue #126).
	PersonCover? cover;

	///  The member of the space this person is, empty when they are nobody in particular.
	/// 
	///  <p>
	///  The {@link UserEntry#name} of a user. Written by issue #128 and carried here unread: this
	///  build stores it and answers it and draws no conclusion from it.
	///  </p>
	String user;

	///  The ids that were merged into this person, see <code>?action=merge-persons</code>.
	/// 
	///  <p>
	///  Answered so that a client can recognise a tag it read before a merge. The server resolves
	///  them itself on every read, so nothing has to.
	///  </p>
	List<PersonAlias> aliases;

	/// Creates a Person.
	Person({
			this.id = "", 
			this.name = "", 
			this.nickname = "", 
			this.cover, 
			this.user = "", 
			this.aliases = const [], 
	});

	/// Parses a Person from a string source.
	static Person? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a Person instance from the given reader.
	static Person read(JsonReader json) {
		Person result = Person();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "Person";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "id": {
				id = json.expectString();
				break;
			}
			case "name": {
				name = json.expectString();
				break;
			}
			case "nickname": {
				nickname = json.expectString();
				break;
			}
			case "cover": {
				cover = json.tryNull() ? null : PersonCover.read(json);
				break;
			}
			case "user": {
				user = json.expectString();
				break;
			}
			case "aliases": {
				json.expectArray();
				aliases = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = PersonAlias.read(json);
						if (value != null) {
							aliases.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("id");
		json.addString(id);

		json.addKey("name");
		json.addString(name);

		json.addKey("nickname");
		json.addString(nickname);

		var _cover = cover;
		if (_cover != null) {
			json.addKey("cover");
			_cover.writeContent(json);
		}

		json.addKey("user");
		json.addString(user);

		json.addKey("aliases");
		json.startArray();
		for (var _element in aliases) {
			_element.writeContent(json);
		}
		json.endArray();
	}

}

///  One identifier a {@link Person} answers to besides their own, see {@link Person#aliases}.
/// 
///  <p>
///  A message and not a plain string: the Dart backend of the model generator mis-types a
///  <code>repeated string</code> field, see {@link UploadCheck#hashes}.
///  </p>
class PersonAlias extends _JsonObject {
	///  The identifier that was merged away.
	String id;

	/// Creates a PersonAlias.
	PersonAlias({
			this.id = "", 
	});

	/// Parses a PersonAlias from a string source.
	static PersonAlias? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a PersonAlias instance from the given reader.
	static PersonAlias read(JsonReader json) {
		PersonAlias result = PersonAlias();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "PersonAlias";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "id": {
				id = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("id");
		json.addString(id);
	}

}

///  The face a {@link Person} is shown by, see {@link Person#cover}.
class PersonCover extends _JsonObject {
	///  The photograph, as a path relative to the space root, <code>/</code> as separator.
	String path;

	///  Which face of it, see {@link FaceInfo#index}.
	int face;

	/// Creates a PersonCover.
	PersonCover({
			this.path = "", 
			this.face = 0, 
	});

	/// Parses a PersonCover from a string source.
	static PersonCover? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a PersonCover instance from the given reader.
	static PersonCover read(JsonReader json) {
		PersonCover result = PersonCover();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "PersonCover";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "path": {
				path = json.expectString();
				break;
			}
			case "face": {
				face = json.expectInt();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("path");
		json.addString(path);

		json.addKey("face");
		json.addNumber(face);
	}

}

///  The people of a space, answered by <code>?type=people</code>.
class PersonList extends _JsonObject {
	///  Every person of the register, in the order they were created; merged ones are not here.
	List<Person> people;

	/// Creates a PersonList.
	PersonList({
			this.people = const [], 
	});

	/// Parses a PersonList from a string source.
	static PersonList? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a PersonList instance from the given reader.
	static PersonList read(JsonReader json) {
		PersonList result = PersonList();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "PersonList";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "people": {
				json.expectArray();
				people = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = Person.read(json);
						if (value != null) {
							people.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("people");
		json.startArray();
		for (var _element in people) {
			_element.writeContent(json);
		}
		json.endArray();
	}

}

///  What <code>?action=create-person</code> asks for.
class PersonCreate extends _JsonObject {
	///  The name of the new person; blanks are trimmed and an empty name is refused.
	/// 
	///  <p>
	///  The typed string, which may carry the {@link Person#nickname} in the convention
	///  <code>&lt;name&gt; (&lt;nickname&gt;)</code>; the server splits it, see issue #146.
	///  </p>
	String name;

	/// Creates a PersonCreate.
	PersonCreate({
			this.name = "", 
	});

	/// Parses a PersonCreate from a string source.
	static PersonCreate? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a PersonCreate instance from the given reader.
	static PersonCreate read(JsonReader json) {
		PersonCreate result = PersonCreate();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "PersonCreate";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "name": {
				name = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("name");
		json.addString(name);
	}

}

///  What <code>?action=rename-person</code> asks for.
class PersonRename extends _JsonObject {
	///  The {@link Person#id} to rename; an alias of a person names that person.
	String id;

	///  The new name; blanks are trimmed and an empty name is refused.
	/// 
	///  <p>
	///  The typed string, split like {@link PersonCreate#name}: a name without a parenthesis
	///  clears the {@link Person#nickname} the person had, see issue #146.
	///  </p>
	String name;

	/// Creates a PersonRename.
	PersonRename({
			this.id = "", 
			this.name = "", 
	});

	/// Parses a PersonRename from a string source.
	static PersonRename? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a PersonRename instance from the given reader.
	static PersonRename read(JsonReader json) {
		PersonRename result = PersonRename();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "PersonRename";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "id": {
				id = json.expectString();
				break;
			}
			case "name": {
				name = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("id");
		json.addString(id);

		json.addKey("name");
		json.addString(name);
	}

}

///  What <code>?action=merge-persons</code> asks for: two people who are one.
/// 
///  <p>
///  The one that is kept keeps its id, its name and its cover; the other becomes an alias of it and
///  is gone from every listing. No album is rewritten, see {@link Person#aliases}.
///  </p>
class PersonMerge extends _JsonObject {
	///  The {@link Person#id} that survives.
	String into;

	///  The {@link Person#id} that becomes an alias of {@link #into}.
	String from;

	/// Creates a PersonMerge.
	PersonMerge({
			this.into = "", 
			this.from = "", 
	});

	/// Parses a PersonMerge from a string source.
	static PersonMerge? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a PersonMerge instance from the given reader.
	static PersonMerge read(JsonReader json) {
		PersonMerge result = PersonMerge();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "PersonMerge";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "into": {
				into = json.expectString();
				break;
			}
			case "from": {
				from = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("into");
		json.addString(into);

		json.addKey("from");
		json.addString(from);
	}

}

///  What <code>?action=link-person</code> asks for: that a person of the register <em>is</em> a
///  member of the space, see issue #128.
/// 
///  <p>
///  The link is stored on the person ({@link Person#user}) and nowhere else, so there is one place
///  to write and one to read; {@link UserEntry#person} is the same link answered from the other end.
///  </p>
/// 
///  <p>
///  An administrator links anybody to anybody. A member who may edit links a person to
///  <em>themselves</em> and to nobody else: saying "this is me" is a statement about oneself, and
///  saying "this is Anna" about somebody else's account is not.
///  </p>
class PersonLink extends _JsonObject {
	///  The {@link Person#id} to link; an alias of a person names that person.
	String id;

	///  The {@link UserEntry#name} of the member this person is; the empty string unlinks.
	/// 
	///  <p>
	///  One member is at most one person: linking a member that another person already claims is
	///  refused, and so is merging two people who are both linked &mdash; whoever wants that says
	///  first which of the two links is the wrong one.
	///  </p>
	String user;

	/// Creates a PersonLink.
	PersonLink({
			this.id = "", 
			this.user = "", 
	});

	/// Parses a PersonLink from a string source.
	static PersonLink? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a PersonLink instance from the given reader.
	static PersonLink read(JsonReader json) {
		PersonLink result = PersonLink();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "PersonLink";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "id": {
				id = json.expectString();
				break;
			}
			case "user": {
				user = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("id");
		json.addString(id);

		json.addKey("user");
		json.addString(user);
	}

}

///  What <code>?action=tag-faces</code> asks for: decisions about the faces of one album.
/// 
///  <p>
///  Every assignment is carried out on its own and the whole request is refused if any one of them
///  cannot be: nothing is written until every name, index and person in it is known, so an album is
///  never left half tagged.
///  </p>
class TagFaces extends _JsonObject {
	///  The decisions to store.
	List<FaceAssignment> faces;

	/// Creates a TagFaces.
	TagFaces({
			this.faces = const [], 
	});

	/// Parses a TagFaces from a string source.
	static TagFaces? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a TagFaces instance from the given reader.
	static TagFaces read(JsonReader json) {
		TagFaces result = TagFaces();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "TagFaces";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "faces": {
				json.expectArray();
				faces = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = FaceAssignment.read(json);
						if (value != null) {
							faces.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("faces");
		json.startArray();
		for (var _element in faces) {
			_element.writeContent(json);
		}
		json.endArray();
	}

}

///  What <code>?action=relabel</code> asks for: one label of an album renamed or removed on every
///  photograph carrying it, see issue #213.
class LabelChange extends _JsonObject {
	///  The label as the photographs carry it.
	String from;

	///  The new label; empty removes the label from every photograph.
	/// 
	///  <p>
	///  A share link on the album showing {@link #from} is carried along to the new name; a removal
	///  leaves such a link showing nothing.
	///  </p>
	String to;

	/// Creates a LabelChange.
	LabelChange({
			this.from = "", 
			this.to = "", 
	});

	/// Parses a LabelChange from a string source.
	static LabelChange? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a LabelChange instance from the given reader.
	static LabelChange read(JsonReader json) {
		LabelChange result = LabelChange();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "LabelChange";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "from": {
				from = json.expectString();
				break;
			}
			case "to": {
				to = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("from");
		json.addString(from);

		json.addKey("to");
		json.addString(to);
	}

}

///  One decision about one face, see {@link TagFaces}.
class FaceAssignment extends _JsonObject {
	///  The {@link ImagePart#name} of the photograph in the addressed album.
	String image;

	///  Which of its faces, the {@link FaceInfo#index} of the answer this client read.
	/// 
	///  <p>
	///  The box is copied from that {@link FaceInfo} into the stored {@link FaceTag}, so a client
	///  that decides about a face the server found never sends coordinates at all.
	///  </p>
	/// 
	///  <p>
	///  Ignored where a box is given, see {@link #x}: a hand-marked face is <em>not</em> one of the
	///  answered faces, so there is no index that could name it.
	///  </p>
	int face;

	///  The left edge of a hand-marked face, as a fraction of the width of the picture as it is
	///  shown; issue #147.
	/// 
	///  <p>
	///  <b>A box is given exactly when any of {@link #x}, {@link #y}, {@link #w} and {@link #h} is
	///  not zero</b>, and it is then read instead of {@link #face}. That is how somebody marks a face
	///  the detector missed: the viewer's edit-persons mode draws a rectangle on the photograph and
	///  names it, and what arrives here is that rectangle.
	///  </p>
	/// 
	///  <p>
	///  The frame is the one the client draws in and the one every {@link FaceInfo} is answered in
	///  (issue #142): normalised to <code>0..1</code> of the picture <em>upright</em> — the EXIF
	///  orientation of the file applied, {@link ImagePart#orientation} not. The server turns it into
	///  the raw raster of the file, which is the one frame a {@link FaceTag} is ever stored in.
	///  </p>
	/// 
	///  <p>
	///  A box that meets one of the answered faces by the overlap that makes two boxes the same face
	///  is that face's decision and carries that face's own box, so marking a face that was found
	///  after all is the very same thing as naming it. A box nothing meets becomes a tag of its own,
	///  which is answered as a {@link FaceInfo} without a cluster, with a crop cut from the original
	///  (issue #155).
	///  </p>
	/// 
	///  <p>
	///  With {@link FaceState#UNDECIDED} a box nothing meets is <em>mark a region here</em> (issue
	///  #155): the server looks for a face in a region of the original around the box &mdash; at least
	///  a square of a fifth of the picture's long side, so that a click sent as a small box will do
	///  &mdash; and stores the face it finds there as a detection of its own, or the box itself as an
	///  undecided region where it finds none. Either way the answer carries the region as a face.
	///  </p>
	/// 
	///  <p>
	///  A box outside <code>0..1</code>, or one with a width or a height that is not positive, is
	///  refused: a face is somewhere on the photograph or it is nowhere.
	///  </p>
	double x;

	///  The top edge of a hand-marked face, as a fraction of the height, see {@link #x}.
	double y;

	///  The width of a hand-marked face, as a fraction of the width, see {@link #x}.
	double w;

	///  The height of a hand-marked face, as a fraction of the height, see {@link #x}.
	double h;

	///  The {@link Person#id} the decision is about; empty exactly for {@link FaceState#NOT_A_FACE}.
	String person;

	///  What is decided; {@link FaceState#UNDECIDED} takes the decision on this box back (issue #138).
	/// 
	///  <p>
	///  Forgetting is idempotent: an <code>UNDECIDED</code> for a box that carries no tag changes
	///  nothing and is no error. The {@link #person} is ignored for it &mdash; what is forgotten is
	///  the decision, whoever it was about.
	///  </p>
	FaceState state;

	/// Creates a FaceAssignment.
	FaceAssignment({
			this.image = "", 
			this.face = 0, 
			this.x = 0.0, 
			this.y = 0.0, 
			this.w = 0.0, 
			this.h = 0.0, 
			this.person = "", 
			this.state = FaceState.undecided, 
	});

	/// Parses a FaceAssignment from a string source.
	static FaceAssignment? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a FaceAssignment instance from the given reader.
	static FaceAssignment read(JsonReader json) {
		FaceAssignment result = FaceAssignment();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "FaceAssignment";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "image": {
				image = json.expectString();
				break;
			}
			case "face": {
				face = json.expectInt();
				break;
			}
			case "x": {
				x = json.expectDouble();
				break;
			}
			case "y": {
				y = json.expectDouble();
				break;
			}
			case "w": {
				w = json.expectDouble();
				break;
			}
			case "h": {
				h = json.expectDouble();
				break;
			}
			case "person": {
				person = json.expectString();
				break;
			}
			case "state": {
				state = readFaceState(json);
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("image");
		json.addString(image);

		json.addKey("face");
		json.addNumber(face);

		json.addKey("x");
		json.addNumber(x);

		json.addKey("y");
		json.addNumber(y);

		json.addKey("w");
		json.addNumber(w);

		json.addKey("h");
		json.addNumber(h);

		json.addKey("person");
		json.addString(person);

		json.addKey("state");
		writeFaceState(json, state);
	}

}

///  A search over the photographs of a space, see issue #227: what a saved search
///  ({@link AlbumKind#SEARCH}) stores in its sidecar and what the search view sends.
/// 
///  <p>
///  <b>A persisted format.</b> The meaning of every criterion is frozen once a build writing it has
///  shipped. A change of meaning, and a new field of an existing criterion, raises {@link #version};
///  a new kind of criterion is a new message. A build reading a query of a {@link #version} it does
///  not know, or a criterion it does not know, refuses to evaluate it and says so (&quot;This search
///  was saved by a newer version&hellip;&quot;) &mdash; it never answers a silently narrower or wider
///  result.
///  </p>
class SearchQuery extends _JsonObject {
	///  The version of the format the query was written in. A query without a version
	///  (<code>0</code>) is read as version <code>1</code>.
	/// 
	///  <ul>
	///  <li><code>1</code>: the criteria of issues #227, #242 and #257.</li>
	///  <li><code>2</code>: a ranking criterion states its own cut, {@link SearchContent#minSimilarity} or
	///  {@link SearchSimilar#minSimilarity} (issue #302). Only a query that states one is written as
	///  version <code>2</code>; every other query stays version <code>1</code>, so that a build that
	///  does not know the cut still answers it. A build of version <code>1</code> would read past
	///  the cut and answer with its own &mdash; a wider or narrower result &mdash;, so it refuses a
	///  query of version <code>2</code> instead.</li>
	///  </ul>
	int version;

	///  The condition a photograph must meet; an empty {@link SearchAnd} for every photograph.
	/// 
	///  <p>
	///  Never absent: a criterion of a newer build is read as nothing, so an absent root (like an
		///  absent member of a {@link SearchAnd}, {@link SearchOr} or {@link SearchNot}) is refused as
	///  unknown rather than read as "everything".
	///  </p>
	SearchCriterion? root;

	///  The keys the photographs found are grouped by, in order, see issue #244: the first makes the
	///  headings, the second the subheadings; empty for the plain result by date.
	/// 
	///  <p>
	///  Up to two are honoured, and the app offers at most two. Presentation alone: the server stores
	///  it with the query of a saved search and evaluates nothing of it &mdash; the headings are
	///  derived by the app on every open and never stored. Not a criterion, so a build that does not
	///  know it answers the same photographs, by date, and {@link #version} stays.
	///  </p>
	List<SearchGroup> groupBy;

	/// Creates a SearchQuery.
	SearchQuery({
			this.version = 0, 
			this.root, 
			this.groupBy = const [], 
	});

	/// Parses a SearchQuery from a string source.
	static SearchQuery? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a SearchQuery instance from the given reader.
	static SearchQuery read(JsonReader json) {
		SearchQuery result = SearchQuery();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "SearchQuery";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "version": {
				version = json.expectInt();
				break;
			}
			case "root": {
				root = json.tryNull() ? null : SearchCriterion.read(json);
				break;
			}
			case "groupBy": {
				json.expectArray();
				groupBy = [];
				while (json.hasNext()) {
					groupBy.add(readSearchGroup(json));
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("version");
		json.addNumber(version);

		var _root = root;
		if (_root != null) {
			json.addKey("root");
			_root.writeTo(json);
		}

		json.addKey("groupBy");
		json.startArray();
		for (var _element in groupBy) {
			writeSearchGroup(json, _element);
		}
		json.endArray();
	}

}

///  A key the photographs found by a {@link SearchQuery} are grouped by, see issue #244.
enum SearchGroup {
	///  The album the photograph lies in, by its path.
	album,
	///  The year of the recording time, in the zone of the device showing it.
	year,
	///  The month of the recording time, in the zone of the device showing it.
	month,
	///  The country ({@link PlaceKind#COUNTRY}).
	country,
	///  The region, the first administrative level ({@link PlaceKind#ADM1}).
	region,
	///  The town ({@link PlaceKind#PLACE}).
	town,
	///  The camera ({@link ImagePart#camera}).
	camera,
}

/// Writes a value of SearchGroup to a JSON stream.
void writeSearchGroup(JsonSink json, SearchGroup value) {
	switch (value) {
		case SearchGroup.album: json.addString("ALBUM"); break;
		case SearchGroup.year: json.addString("YEAR"); break;
		case SearchGroup.month: json.addString("MONTH"); break;
		case SearchGroup.country: json.addString("COUNTRY"); break;
		case SearchGroup.region: json.addString("REGION"); break;
		case SearchGroup.town: json.addString("TOWN"); break;
		case SearchGroup.camera: json.addString("CAMERA"); break;
		default: throw ("No such literal: " + value.name);
	}
}

/// Reads a value of SearchGroup from a JSON stream.
SearchGroup readSearchGroup(JsonReader json) {
	switch (json.expectString()) {
		case "ALBUM": return SearchGroup.album;
		case "YEAR": return SearchGroup.year;
		case "MONTH": return SearchGroup.month;
		case "COUNTRY": return SearchGroup.country;
		case "REGION": return SearchGroup.region;
		case "TOWN": return SearchGroup.town;
		case "CAMERA": return SearchGroup.camera;
		default: return SearchGroup.album;
	}
}

///  Why a search found nothing that is no refusal, see {@link AlbumInfo#searchProblem} and issue #257.
enum SearchProblem {
	///  Nothing is wrong.
	none,
	///  The photograph of a <code>SearchSimilar</code> is gone, or the caller may not see it: the two are
	///  answered alike, so that nobody learns of a photograph they may not see.
	photoNotFound,
	///  The photograph of a <code>SearchSimilar</code> has no vector yet: the background has not described
	///  it (or content search was switched on only lately).
	photoNotDescribed,
}

/// Writes a value of SearchProblem to a JSON stream.
void writeSearchProblem(JsonSink json, SearchProblem value) {
	switch (value) {
		case SearchProblem.none: json.addString("NONE"); break;
		case SearchProblem.photoNotFound: json.addString("PHOTO_NOT_FOUND"); break;
		case SearchProblem.photoNotDescribed: json.addString("PHOTO_NOT_DESCRIBED"); break;
		default: throw ("No such literal: " + value.name);
	}
}

/// Reads a value of SearchProblem from a JSON stream.
SearchProblem readSearchProblem(JsonReader json) {
	switch (json.expectString()) {
		case "NONE": return SearchProblem.none;
		case "PHOTO_NOT_FOUND": return SearchProblem.photoNotFound;
		case "PHOTO_NOT_DESCRIBED": return SearchProblem.photoNotDescribed;
		default: return SearchProblem.none;
	}
}

/// Visitor interface for SearchCriterion.
abstract class SearchCriterionVisitor<R, A> {
	R visitSearchAnd(SearchAnd self, A arg);
	R visitSearchOr(SearchOr self, A arg);
	R visitSearchNot(SearchNot self, A arg);
	R visitSearchPerson(SearchPerson self, A arg);
	R visitSearchDate(SearchDate self, A arg);
	R visitSearchPlace(SearchPlace self, A arg);
	R visitSearchLabel(SearchLabel self, A arg);
	R visitSearchRating(SearchRating self, A arg);
	R visitSearchMedia(SearchMedia self, A arg);
	R visitSearchText(SearchText self, A arg);
	R visitSearchContent(SearchContent self, A arg);
	R visitSearchSimilar(SearchSimilar self, A arg);
	R visitSearchCamera(SearchCamera self, A arg);
	R visitSearchFolder(SearchFolder self, A arg);
}

///  One condition of a {@link SearchQuery}, see issue #227.
/// 
///  <p>
///  A tree: {@link SearchAnd}, {@link SearchOr} and {@link SearchNot} combine the conditions below
///  them, every other kind is a leaf asking one thing of a photograph.
///  </p>
abstract class SearchCriterion extends _JsonObject {
	/// Creates a SearchCriterion.
	SearchCriterion();

	/// Parses a SearchCriterion from a string source.
	static SearchCriterion? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a SearchCriterion instance from the given reader.
	static SearchCriterion? read(JsonReader json) {
		SearchCriterion? result;

		json.expectArray();
		if (!json.hasNext()) {
			return null;
		}

		switch (json.expectString()) {
			case "SearchAnd": result = SearchAnd(); break;
			case "SearchOr": result = SearchOr(); break;
			case "SearchNot": result = SearchNot(); break;
			case "SearchPerson": result = SearchPerson(); break;
			case "SearchDate": result = SearchDate(); break;
			case "SearchPlace": result = SearchPlace(); break;
			case "SearchLabel": result = SearchLabel(); break;
			case "SearchRating": result = SearchRating(); break;
			case "SearchMedia": result = SearchMedia(); break;
			case "SearchText": result = SearchText(); break;
			case "SearchContent": result = SearchContent(); break;
			case "SearchSimilar": result = SearchSimilar(); break;
			case "SearchCamera": result = SearchCamera(); break;
			case "SearchFolder": result = SearchFolder(); break;
			default: result = null;
		}

		if (!json.hasNext() || json.tryNull()) {
			return null;
		}

		if (result == null) {
			json.skipAnyValue();
		} else {
			result._readContent(json);
		}
		json.endArray();

		return result;
	}

	R visitSearchCriterion<R, A>(SearchCriterionVisitor<R, A> v, A arg);

}

///  Every one of the given conditions holds; an empty list holds for every photograph.
class SearchAnd extends SearchCriterion {
	///  The conditions that must all hold.
	List<SearchCriterion> criteria;

	/// Creates a SearchAnd.
	SearchAnd({
			this.criteria = const [], 
	});

	/// Parses a SearchAnd from a string source.
	static SearchAnd? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a SearchAnd instance from the given reader.
	static SearchAnd read(JsonReader json) {
		SearchAnd result = SearchAnd();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "SearchAnd";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "criteria": {
				json.expectArray();
				criteria = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = SearchCriterion.read(json);
						if (value != null) {
							criteria.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("criteria");
		json.startArray();
		for (var _element in criteria) {
			_element.writeTo(json);
		}
		json.endArray();
	}

	@override
	R visitSearchCriterion<R, A>(SearchCriterionVisitor<R, A> v, A arg) => v.visitSearchAnd(this, arg);

}

///  At least one of the given conditions holds; an empty list holds for no photograph.
class SearchOr extends SearchCriterion {
	///  The conditions of which one must hold.
	List<SearchCriterion> criteria;

	/// Creates a SearchOr.
	SearchOr({
			this.criteria = const [], 
	});

	/// Parses a SearchOr from a string source.
	static SearchOr? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a SearchOr instance from the given reader.
	static SearchOr read(JsonReader json) {
		SearchOr result = SearchOr();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "SearchOr";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "criteria": {
				json.expectArray();
				criteria = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = SearchCriterion.read(json);
						if (value != null) {
							criteria.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("criteria");
		json.startArray();
		for (var _element in criteria) {
			_element.writeTo(json);
		}
		json.endArray();
	}

	@override
	R visitSearchCriterion<R, A>(SearchCriterionVisitor<R, A> v, A arg) => v.visitSearchOr(this, arg);

}

///  The given condition does not hold.
class SearchNot extends SearchCriterion {
	///  The condition that must not hold; never absent, see {@link SearchQuery#root}.
	SearchCriterion? criterion;

	/// Creates a SearchNot.
	SearchNot({
			this.criterion, 
	});

	/// Parses a SearchNot from a string source.
	static SearchNot? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a SearchNot instance from the given reader.
	static SearchNot read(JsonReader json) {
		SearchNot result = SearchNot();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "SearchNot";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "criterion": {
				criterion = json.tryNull() ? null : SearchCriterion.read(json);
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		var _criterion = criterion;
		if (_criterion != null) {
			json.addKey("criterion");
			_criterion.writeTo(json);
		}
	}

	@override
	R visitSearchCriterion<R, A>(SearchCriterionVisitor<R, A> v, A arg) => v.visitSearchNot(this, arg);

}

///  The given person is in the photograph: somebody confirmed a face of the photograph as that
///  person (a {@link FaceTag} of {@link FaceState#CONFIRMED}), see issue #125, or the server
///  recognises an undecided face of it as that person (the suggestion of a face, see issue #341).
///  Both count alike, and so does the "not" of this criterion.
/// 
///  <p>
///  Compared through the merges of the register: a person merged into another one afterwards is
///  the one it was merged into, see {@link Person#aliases}.
///  </p>
class SearchPerson extends SearchCriterion {
	///  The {@link Person#id}.
	String person;

	/// Creates a SearchPerson.
	SearchPerson({
			this.person = "", 
	});

	/// Parses a SearchPerson from a string source.
	static SearchPerson? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a SearchPerson instance from the given reader.
	static SearchPerson read(JsonReader json) {
		SearchPerson result = SearchPerson();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "SearchPerson";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "person": {
				person = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("person");
		json.addString(person);
	}

	@override
	R visitSearchCriterion<R, A>(SearchCriterionVisitor<R, A> v, A arg) => v.visitSearchPerson(this, arg);

}

///  The photograph was taken in the given span of time: {@link ImagePart#date} at or after
///  {@link #from} and before {@link #to}. A photograph without a date never matches.
class SearchDate extends SearchCriterion {
	///  The first instant, in milliseconds since the epoch; <code>0</code> for no lower bound.
	int from;

	///  The first instant no longer in the span (exclusive); <code>0</code> for no upper bound.
	int to;

	/// Creates a SearchDate.
	SearchDate({
			this.from = 0, 
			this.to = 0, 
	});

	/// Parses a SearchDate from a string source.
	static SearchDate? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a SearchDate instance from the given reader.
	static SearchDate read(JsonReader json) {
		SearchDate result = SearchDate();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "SearchDate";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "from": {
				from = json.expectInt();
				break;
			}
			case "to": {
				to = json.expectInt();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("from");
		json.addNumber(from);

		json.addKey("to");
		json.addNumber(to);
	}

	@override
	R visitSearchCriterion<R, A>(SearchCriterionVisitor<R, A> v, A arg) => v.visitSearchDate(this, arg);

}

///  The photograph was taken in the given place: one of its {@link ImagePart#places place tags},
///  at any level, is the given GeoNames entry (issue #234). A state matches every photograph of its
///  towns.
class SearchPlace extends SearchCriterion {
	///  The {@link PlaceTag#geonameId}.
	int geonameId;

	/// Creates a SearchPlace.
	SearchPlace({
			this.geonameId = 0, 
	});

	/// Parses a SearchPlace from a string source.
	static SearchPlace? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a SearchPlace instance from the given reader.
	static SearchPlace read(JsonReader json) {
		SearchPlace result = SearchPlace();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "SearchPlace";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "geonameId": {
				geonameId = json.expectInt();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("geonameId");
		json.addNumber(geonameId);
	}

	@override
	R visitSearchCriterion<R, A>(SearchCriterionVisitor<R, A> v, A arg) => v.visitSearchPlace(this, arg);

}

///  The photograph carries the given label, compared exactly, see {@link ImagePart#labels}.
class SearchLabel extends SearchCriterion {
	///  The label.
	String label;

	/// Creates a SearchLabel.
	SearchLabel({
			this.label = "", 
	});

	/// Parses a SearchLabel from a string source.
	static SearchLabel? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a SearchLabel instance from the given reader.
	static SearchLabel read(JsonReader json) {
		SearchLabel result = SearchLabel();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "SearchLabel";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "label": {
				label = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("label");
		json.addString(label);
	}

	@override
	R visitSearchCriterion<R, A>(SearchCriterionVisitor<R, A> v, A arg) => v.visitSearchLabel(this, arg);

}

///  The photograph is rated at least the given {@link ImagePart#rating}.
class SearchRating extends SearchCriterion {
	///  The lowest rating that matches, from <code>-2</code> to <code>2</code>.
	int min;

	/// Creates a SearchRating.
	SearchRating({
			this.min = 0, 
	});

	/// Parses a SearchRating from a string source.
	static SearchRating? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a SearchRating instance from the given reader.
	static SearchRating read(JsonReader json) {
		SearchRating result = SearchRating();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "SearchRating";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "min": {
				min = json.expectInt();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("min");
		json.addNumber(min);
	}

	@override
	R visitSearchCriterion<R, A>(SearchCriterionVisitor<R, A> v, A arg) => v.visitSearchRating(this, arg);

}

///  The photograph is a video, or a still picture, see {@link ImagePart#kind}.
class SearchMedia extends SearchCriterion {
	///  <code>true</code> for videos, <code>false</code> for still pictures.
	bool video;

	/// Creates a SearchMedia.
	SearchMedia({
			this.video = false, 
	});

	/// Parses a SearchMedia from a string source.
	static SearchMedia? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a SearchMedia instance from the given reader.
	static SearchMedia read(JsonReader json) {
		SearchMedia result = SearchMedia();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "SearchMedia";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "video": {
				video = json.expectBool();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("video");
		json.addBool(video);
	}

	@override
	R visitSearchCriterion<R, A>(SearchCriterionVisitor<R, A> v, A arg) => v.visitSearchMedia(this, arg);

}

///  Every word of the given text occurs, ignoring case, as the start of a word or by its German or
///  English stem, in the photograph's {@link ImagePart#comment}, its {@link ImagePart#labels}, the
///  names of its {@link ImagePart#places}, or the {@link AlbumInfo#title} or
///  {@link AlbumInfo#subTitle} of the album it lies in.
/// 
///  <p>
///  Where the text stands alone &mdash; the root of the query is a {@link SearchText}, or a
///  {@link SearchAnd} all of whose members are &mdash; one word of it at least must occur in the
///  photograph itself (its comment, labels or place names): the album's title alone finds no
///  photograph then. Beside any other criterion, and inside a {@link SearchNot}, the album's title
///  counts as the photograph's own words do.
///  </p>
class SearchText extends SearchCriterion {
	///  The text looked for; blanks around it are ignored, and an empty text matches everything.
	String text;

	/// Creates a SearchText.
	SearchText({
			this.text = "", 
	});

	/// Parses a SearchText from a string source.
	static SearchText? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a SearchText instance from the given reader.
	static SearchText read(JsonReader json) {
		SearchText result = SearchText();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "SearchText";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "text": {
				text = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("text");
		json.addString(text);
	}

	@override
	R visitSearchCriterion<R, A>(SearchCriterionVisitor<R, A> v, A arg) => v.visitSearchText(this, arg);

}

///  The photograph shows what the given text describes, see issue #257: the content search.
/// 
///  <p>
///  Unlike every other criterion it <em>ranks</em>: the text is turned into a vector by the
///  embedder of the server, and the photographs are answered by how near their vectors are to it,
///  the nearest first ({@link ImagePart#score}), those too far from it cut. It stands alone as the
///  {@link SearchQuery#root}, or once among the members of the root's {@link SearchAnd}, whose other
///  members narrow what is ranked; inside a {@link SearchOr} or a {@link SearchNot} it is refused,
///  as it is next to a {@link SearchSimilar}. A saved search stores the text, never a vector: a new
///  model only embeds the text again.
///  </p>
class SearchContent extends SearchCriterion {
	///  What the photographs show, in any language; blanks around it are ignored, and it is never empty.
	String text;

	///  The score below which a photograph is not answered (issue #302); <code>0</code> for the cut
	///  of the space, {@link SearchOptions#contentThreshold}. A value above <code>1</code> is read as
	///  <code>1</code>, a negative one as <code>0</code>. A query stating it is written as
	///  {@link SearchQuery#version} <code>2</code>.
	double minSimilarity;

	/// Creates a SearchContent.
	SearchContent({
			this.text = "", 
			this.minSimilarity = 0.0, 
	});

	/// Parses a SearchContent from a string source.
	static SearchContent? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a SearchContent instance from the given reader.
	static SearchContent read(JsonReader json) {
		SearchContent result = SearchContent();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "SearchContent";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "text": {
				text = json.expectString();
				break;
			}
			case "minSimilarity": {
				minSimilarity = json.expectDouble();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("text");
		json.addString(text);

		json.addKey("minSimilarity");
		json.addNumber(minSimilarity);
	}

	@override
	R visitSearchCriterion<R, A>(SearchCriterionVisitor<R, A> v, A arg) => v.visitSearchContent(this, arg);

}

///  The photograph looks like the given one, see issue #257: "More like this", the content search
///  with a photograph as its query.
/// 
///  <p>
///  It ranks like a {@link SearchContent}: the photographs are answered by how near the vector of
///  their picture is to the one of the given photograph (a video by its poster), the nearest first
///  ({@link ImagePart#score}), those too far from it cut, the photograph itself never. It stands
///  where a {@link SearchContent} may stand, and <b>a query ranks once</b>: a {@link SearchSimilar}
///  next to a {@link SearchContent} is refused with a sentence (a text and a photograph are two
///  questions, and no weighting of the two is meant), as is a second one. The text of a search
///  holding it is a {@link SearchText}, which narrows.
///  </p>
/// 
///  <p>
///  The reference is a {@link PhotoRef}, as a part of a collection holds it: the path relative to the
///  space root is what the app sends, the content hash is filled in by the server when a saved search
///  stores it, so that the search still finds its photograph after a move or a rename. A saved search
///  stores the reference, never a vector. Where the photograph is gone, or the caller may not see it,
///  the search answers nothing and {@link SearchProblem#PHOTO_NOT_FOUND} &mdash; the same for both,
///  and its reference left out of the query answered; where it has no vector yet,
///  {@link SearchProblem#PHOTO_NOT_DESCRIBED}. The vector is the one the index holds: no embedder is
///  asked.
///  </p>
class SearchSimilar extends SearchCriterion {
	///  The photograph to compare with; never absent, see above.
	PhotoRef? ref;

	///  The cosine below which a photograph is not answered (issue #302); <code>0</code> for the cut
	///  of the space, {@link SearchOptions#similarThreshold}. Read and written as
	///  {@link SearchContent#minSimilarity} is.
	double minSimilarity;

	/// Creates a SearchSimilar.
	SearchSimilar({
			this.ref, 
			this.minSimilarity = 0.0, 
	});

	/// Parses a SearchSimilar from a string source.
	static SearchSimilar? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a SearchSimilar instance from the given reader.
	static SearchSimilar read(JsonReader json) {
		SearchSimilar result = SearchSimilar();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "SearchSimilar";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "ref": {
				ref = json.tryNull() ? null : PhotoRef.read(json);
				break;
			}
			case "minSimilarity": {
				minSimilarity = json.expectDouble();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		var _ref = ref;
		if (_ref != null) {
			json.addKey("ref");
			_ref.writeContent(json);
		}

		json.addKey("minSimilarity");
		json.addNumber(minSimilarity);
	}

	@override
	R visitSearchCriterion<R, A>(SearchCriterionVisitor<R, A> v, A arg) => v.visitSearchSimilar(this, arg);

}

///  The photograph was taken with the given camera, compared exactly, see {@link ImagePart#camera}.
class SearchCamera extends SearchCriterion {
	///  The camera label; the empty label matches nothing.
	String camera;

	/// Creates a SearchCamera.
	SearchCamera({
			this.camera = "", 
	});

	/// Parses a SearchCamera from a string source.
	static SearchCamera? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a SearchCamera instance from the given reader.
	static SearchCamera read(JsonReader json) {
		SearchCamera result = SearchCamera();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "SearchCamera";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "camera": {
				camera = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("camera");
		json.addString(camera);
	}

	@override
	R visitSearchCriterion<R, A>(SearchCriterionVisitor<R, A> v, A arg) => v.visitSearchCamera(this, arg);

}

///  The photograph lies in the given folder or below it.
/// 
///  <p>
///  Not offered by the app in this build: where a saved search lies already says where it looks.
///  Kept in the format for a later search over several folders.
///  </p>
class SearchFolder extends SearchCriterion {
	///  The folder relative to the root of the space, <code>/</code>-separated; empty for the root.
	String path;

	/// Creates a SearchFolder.
	SearchFolder({
			this.path = "", 
	});

	/// Parses a SearchFolder from a string source.
	static SearchFolder? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a SearchFolder instance from the given reader.
	static SearchFolder read(JsonReader json) {
		SearchFolder result = SearchFolder();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "SearchFolder";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "path": {
				path = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("path");
		json.addString(path);
	}

	@override
	R visitSearchCriterion<R, A>(SearchCriterionVisitor<R, A> v, A arg) => v.visitSearchFolder(this, arg);

}

///  What the search view offers to choose from in a folder, see issue #227 and
///  <code>&lt;folder&gt;/?type=search-options</code>.
/// 
///  <p>
///  Derived from the photographs below the folder that the caller may see, never stored.
///  </p>
class SearchOptions extends _JsonObject {
	///  The persons confirmed in at least one of the photographs, by name.
	List<Person> persons;

	///  The places the photographs were taken in, every level, each once, in the caller's language.
	List<PlaceTag> places;

	///  The labels the photographs carry, each once, sorted.
	List<LabelName> labels;

	///  The cameras the photographs were taken with, each once, sorted.
	List<CameraName> cameras;

	///  Whether the space has its content search switched on (issue #257), so that the search view
	///  offers to look for what the photographs show ({@link SearchContent}). Whether the embedder
	///  can answer right now is not said here: a search it cannot answer is refused with the reason.
	bool content;

	///  The score below which the space's search by a text ({@link SearchContent}) answers no
	///  photograph where the query states no cut of its own (issue #302): the space's setting
	///  ({@link ContentThresholds#text}), else the server's built-in cut. Answered where
	///  {@link #content} is on, <code>0</code> otherwise.
	double contentThreshold;

	///  The cosine below which "More like this" ({@link SearchSimilar}) answers no photograph where
	///  the query states no cut of its own, see {@link #contentThreshold}.
	double similarThreshold;

	/// Creates a SearchOptions.
	SearchOptions({
			this.persons = const [], 
			this.places = const [], 
			this.labels = const [], 
			this.cameras = const [], 
			this.content = false, 
			this.contentThreshold = 0.0, 
			this.similarThreshold = 0.0, 
	});

	/// Parses a SearchOptions from a string source.
	static SearchOptions? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a SearchOptions instance from the given reader.
	static SearchOptions read(JsonReader json) {
		SearchOptions result = SearchOptions();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "SearchOptions";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "persons": {
				json.expectArray();
				persons = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = Person.read(json);
						if (value != null) {
							persons.add(value);
						}
					}
				}
				break;
			}
			case "places": {
				json.expectArray();
				places = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = PlaceTag.read(json);
						if (value != null) {
							places.add(value);
						}
					}
				}
				break;
			}
			case "labels": {
				json.expectArray();
				labels = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = LabelName.read(json);
						if (value != null) {
							labels.add(value);
						}
					}
				}
				break;
			}
			case "cameras": {
				json.expectArray();
				cameras = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = CameraName.read(json);
						if (value != null) {
							cameras.add(value);
						}
					}
				}
				break;
			}
			case "content": {
				content = json.expectBool();
				break;
			}
			case "contentThreshold": {
				contentThreshold = json.expectDouble();
				break;
			}
			case "similarThreshold": {
				similarThreshold = json.expectDouble();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("persons");
		json.startArray();
		for (var _element in persons) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("places");
		json.startArray();
		for (var _element in places) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("labels");
		json.startArray();
		for (var _element in labels) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("cameras");
		json.startArray();
		for (var _element in cameras) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("content");
		json.addBool(content);

		json.addKey("contentThreshold");
		json.addNumber(contentThreshold);

		json.addKey("similarThreshold");
		json.addNumber(similarThreshold);
	}

}

///  A camera label, see {@link ImagePart#camera} and {@link SearchOptions#cameras}.
class CameraName extends _JsonObject {
	///  The label.
	String name;

	/// Creates a CameraName.
	CameraName({
			this.name = "", 
	});

	/// Parses a CameraName from a string source.
	static CameraName? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a CameraName instance from the given reader.
	static CameraName read(JsonReader json) {
		CameraName result = CameraName();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "CameraName";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "name": {
				name = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("name");
		json.addString(name);
	}

}

///  The folders below a folder that match what was typed into the folder picker's search field, see
///  issue #261 and <code>&lt;folder&gt;/?type=folders&amp;q=&lt;text&gt;</code>.
/// 
///  <p>
///  Answered from what the server knows of every folder without opening an image &mdash; the
///  sidecar, the folder name and what the background recorded &mdash;, limited to the folders the
///  caller may see. Derived on every request, never stored.
///  </p>
class FolderMatches extends _JsonObject {
	///  The matching folders, the best first, at most as many as were asked for.
	List<FolderMatch> folders;

	///  Whether more folders matched than {@link #folders} holds.
	bool more;

	///  The listing of the folder the first of {@link #folders} lies in, exactly as
	///  <code>&lt;that folder&gt;/?type=json</code> answers it the caller: only with
	///  <code>&amp;near=</code>, so that the picker of a move shows the album it suggests after one
	///  request, see issue #329.
	/// 
	///  <p>
	///  Missing where nothing was found, where that request would refuse the folder or answer no
	///  listing, and from a server before issue #329: the app then asks for the folder itself.
	///  </p>
	ListingInfo? listing;

	/// Creates a FolderMatches.
	FolderMatches({
			this.folders = const [], 
			this.more = false, 
			this.listing, 
	});

	/// Parses a FolderMatches from a string source.
	static FolderMatches? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a FolderMatches instance from the given reader.
	static FolderMatches read(JsonReader json) {
		FolderMatches result = FolderMatches();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "FolderMatches";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "folders": {
				json.expectArray();
				folders = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = FolderMatch.read(json);
						if (value != null) {
							folders.add(value);
						}
					}
				}
				break;
			}
			case "more": {
				more = json.expectBool();
				break;
			}
			case "listing": {
				listing = json.tryNull() ? null : ListingInfo.read(json);
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("folders");
		json.startArray();
		for (var _element in folders) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("more");
		json.addBool(more);

		var _listing = listing;
		if (_listing != null) {
			json.addKey("listing");
			_listing.writeContent(json);
		}
	}

}

///  One folder of {@link FolderMatches}.
class FolderMatch extends _JsonObject {
	///  The folder's path below the folder that was asked, its names separated by <code>/</code>,
	///  never empty.
	String path;

	///  The folder as the listing above it shows its tile: its name, title, subtitle, date and kind;
	///  no picture, unless the request asked for pictures (<code>&amp;pictures=true</code> with a text,
	///  issue #332): then the tile exactly as the listing above it shows it the caller, its index
	///  picture included.
	FolderInfo? folder;

	/// Creates a FolderMatch.
	FolderMatch({
			this.path = "", 
			this.folder, 
	});

	/// Parses a FolderMatch from a string source.
	static FolderMatch? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a FolderMatch instance from the given reader.
	static FolderMatch read(JsonReader json) {
		FolderMatch result = FolderMatch();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "FolderMatch";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "path": {
				path = json.expectString();
				break;
			}
			case "folder": {
				folder = json.tryNull() ? null : FolderInfo.read(json);
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("path");
		json.addString(path);

		var _folder = folder;
		if (_folder != null) {
			json.addKey("folder");
			_folder.writeContent(json);
		}
	}

}

///  What arrived from others, the bell of issue #268: <code>&lt;data&gt;/?type=news</code>, answered
///  to a member of the space only.
/// 
///  <p>
///  An entry is the photographs one person made arrive in one album in one burst of time &mdash; an
///  upload (by a member, a contact through a link, a device into a shared album) or a move out of the
///  inbox into an album, the moment the photographs appear for everybody else. The caller's own
///  uploads and moves are never an entry for them, and an entry holds only what the caller may see
///  in its album (rights, clearance, never the trash): a photograph hidden from them is neither
///  shown nor counted, and an entry of hidden photographs alone is not answered at all.
///  </p>
/// 
///  <p>
///  Derived on every request from the index of the space, where the events are read from the upload
///  attribution of the albums' <code>.hashes.json</code> and the read marks are kept per member:
///  the same on every device of the member, and gone with a rebuild of the index, after which what
///  arrived before the rebuild counts as read.
///  </p>
class NewsInfo extends _JsonObject {
	///  How many {@link #entries} are unread; all that <code>?type=news-count</code> answers.
	int count;

	///  The entries, the unread ones first, each part the most recent first; empty for
	///  <code>?type=news-count</code>. What arrived more than 90 days ago is left out, and so is
	///  everything beyond the first 200 entries.
	List<NewsEntry> entries;

	/// Creates a NewsInfo.
	NewsInfo({
			this.count = 0, 
			this.entries = const [], 
	});

	/// Parses a NewsInfo from a string source.
	static NewsInfo? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a NewsInfo instance from the given reader.
	static NewsInfo read(JsonReader json) {
		NewsInfo result = NewsInfo();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "NewsInfo";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "count": {
				count = json.expectInt();
				break;
			}
			case "entries": {
				json.expectArray();
				entries = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = NewsEntry.read(json);
						if (value != null) {
							entries.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("count");
		json.addNumber(count);

		json.addKey("entries");
		json.startArray();
		for (var _element in entries) {
			_element.writeContent(json);
		}
		json.endArray();
	}

}

///  One entry of {@link NewsInfo}: what one person made arrive in one album at one time.
class NewsEntry extends _JsonObject {
	///  What names this entry in {@link NewsRead#keys}: the same for every member and on every
	///  request, while the entry's first photograph stays where it is. Not called <code>key</code>:
	///  the Dart reader of the generator shadows a field of that name.
	String id;

	///  The album, its path below the root of the space with <code>/</code> between the folders.
	String album;

	///  The title of the album, its folder name where it has none.
	String title;

	///  Who made the photographs arrive, as named when they did: a member's name, a contact's, a link's label.
	String who;

	///  When the first photograph of the entry arrived, milliseconds since the epoch.
	int first;

	///  When the last photograph of the entry arrived, milliseconds since the epoch.
	int last;

	///  Whether any photograph of the entry is unread.
	bool unread;

	///  The photographs the caller may see, in the order of their album.
	List<NewsPhoto> photos;

	/// Creates a NewsEntry.
	NewsEntry({
			this.id = "", 
			this.album = "", 
			this.title = "", 
			this.who = "", 
			this.first = 0, 
			this.last = 0, 
			this.unread = false, 
			this.photos = const [], 
	});

	/// Parses a NewsEntry from a string source.
	static NewsEntry? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a NewsEntry instance from the given reader.
	static NewsEntry read(JsonReader json) {
		NewsEntry result = NewsEntry();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "NewsEntry";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "id": {
				id = json.expectString();
				break;
			}
			case "album": {
				album = json.expectString();
				break;
			}
			case "title": {
				title = json.expectString();
				break;
			}
			case "who": {
				who = json.expectString();
				break;
			}
			case "first": {
				first = json.expectInt();
				break;
			}
			case "last": {
				last = json.expectInt();
				break;
			}
			case "unread": {
				unread = json.expectBool();
				break;
			}
			case "photos": {
				json.expectArray();
				photos = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = NewsPhoto.read(json);
						if (value != null) {
							photos.add(value);
						}
					}
				}
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("id");
		json.addString(id);

		json.addKey("album");
		json.addString(album);

		json.addKey("title");
		json.addString(title);

		json.addKey("who");
		json.addString(who);

		json.addKey("first");
		json.addNumber(first);

		json.addKey("last");
		json.addNumber(last);

		json.addKey("unread");
		json.addBool(unread);

		json.addKey("photos");
		json.startArray();
		for (var _element in photos) {
			_element.writeContent(json);
		}
		json.endArray();
	}

}

///  One photograph of a {@link NewsEntry}.
class NewsPhoto extends _JsonObject {
	///  Its file name in the album.
	String name;

	///  Whether it arrived after what the caller marked as read.
	bool unread;

	/// Creates a NewsPhoto.
	NewsPhoto({
			this.name = "", 
			this.unread = false, 
	});

	/// Parses a NewsPhoto from a string source.
	static NewsPhoto? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a NewsPhoto instance from the given reader.
	static NewsPhoto read(JsonReader json) {
		NewsPhoto result = NewsPhoto();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "NewsPhoto";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "name": {
				name = json.expectString();
				break;
			}
			case "unread": {
				unread = json.expectBool();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("name");
		json.addString(name);

		json.addKey("unread");
		json.addBool(unread);
	}

}

///  Marks entries of the bell as read, see {@link NewsInfo}: <code>POST &lt;data&gt;/?action=news-read</code>,
///  answered with the {@link NewsInfo} as it is now.
class NewsRead extends _JsonObject {
	///  The {@link NewsEntry#id ids} of the entries visited.
	List<NewsKey> keys;

	///  Whether every entry is marked as read ("Mark all as read").
	bool all;

	/// Creates a NewsRead.
	NewsRead({
			this.keys = const [], 
			this.all = false, 
	});

	/// Parses a NewsRead from a string source.
	static NewsRead? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a NewsRead instance from the given reader.
	static NewsRead read(JsonReader json) {
		NewsRead result = NewsRead();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "NewsRead";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "keys": {
				json.expectArray();
				keys = [];
				while (json.hasNext()) {
					if (!json.tryNull()) {
						var value = NewsKey.read(json);
						if (value != null) {
							keys.add(value);
						}
					}
				}
				break;
			}
			case "all": {
				all = json.expectBool();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("keys");
		json.startArray();
		for (var _element in keys) {
			_element.writeContent(json);
		}
		json.endArray();

		json.addKey("all");
		json.addBool(all);
	}

}

///  One key of {@link NewsRead#keys}.
class NewsKey extends _JsonObject {
	///  The {@link NewsEntry#id}.
	String id;

	/// Creates a NewsKey.
	NewsKey({
			this.id = "", 
	});

	/// Parses a NewsKey from a string source.
	static NewsKey? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a NewsKey instance from the given reader.
	static NewsKey read(JsonReader json) {
		NewsKey result = NewsKey();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "NewsKey";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "id": {
				id = json.expectString();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("id");
		json.addString(id);
	}

}

///  The settings of a space its administrator makes in the app, see issue #297:
///  <code>GET &lt;data&gt;/?type=space-settings</code> answers them, and
///  <code>POST &lt;data&gt;/?action=space-settings</code> with this message stores them and answers
///  them as they are then.
/// 
///  <p>
///  The administrator's question and decision alone: a member who is no administrator, a share link
///  and a visitor are refused with the server's reason. What is stored is the space's
///  <code>.valbum/space.json</code>, in the format it always had; a key this build does not know is
///  kept as it is written. A change takes effect without a restart.
///  </p>
/// 
///  <p>
///  The fields marked <em>answered</em> say what the server knows around the settings and are
///  ignored on a write.
///  </p>
class SpaceSettings extends _JsonObject {
	///  The name the <code>space.json</code> stores; the folder's name where the file gives none.
	///  Answered never empty.
	/// 
	///  <p>
	///  Kept for the apps before issue #345, which still show and send it; this app neither shows nor
	///  sends it. A library is titled by its top-level folder, and only where that has no title of
	///  its own do the sign-in mails and authenticator apps say this name. A write that leaves it
	///  empty keeps the stored name.
	///  </p>
	String name;

	///  Whether a visitor who is not signed in sees the public photos of the space.
	AnonymousAccess anonymous;

	///  <em>Answered:</em> why {@link #anonymous} decides nothing on this server, empty where it
	///  does: a server that serves one library, or one started with <code>--auth all</code> or
	///  <code>--auth off</code>, decides at its start who may look. A change is refused then.
	String anonymousFixed;

	///  Whether the server looks for faces in the photographs of the space, see issue #124.
	bool faces;

	///  <em>Answered:</em> why the server cannot look for faces on this machine although the space
	///  may ask for it, empty where it can.
	String facesUnavailable;

	///  The map a position is shown on: a URL template with <code>{lat}</code> and
	///  <code>{lon}</code>, see issue #112. Empty on a write for {@link #defaultMapUrl}.
	String mapUrl;

	///  <em>Answered:</em> the map of a space that names none of its own.
	String defaultMapUrl;

	///  The time zone a photograph that says neither its offset nor a GPS time was taken in, an IANA
	///  id such as <code>Europe/Berlin</code>, see issue #183; empty for the server's own zone.
	String timeZone;

	///  <em>Answered:</em> the server's own time zone, which an empty {@link #timeZone} means.
	String serverTimeZone;

	///  The folder of the space's inbox, relative to the space root with <code>/</code> between the
	///  folders, see issue #226.
	String inbox;

	///  <em>Answered:</em> why the {@link #inbox} cannot be changed now, empty where it can: another
	///  inbox would turn the photographs waiting in this one into an ordinary album.
	String inboxFixed;

	///  Whether the server describes every photo of the space for the content search of issue #257:
	///  {@link ContentSwitch#ON} or {@link ContentSwitch#OFF} in an answer. On a write,
	///  {@link ContentSwitch#KEEP} (what an app that does not know the switch sends) leaves the space
	///  as it is.
	ContentSwitch content;

	///  <em>Answered:</em> why the embedder of the content search cannot describe photos now (it is
	///  not reachable, refuses this server's key, is still downloading its model), empty where it
	///  can. Where the switch is off and the embedder runs on this server, it says that nothing is
	///  started before the switch is turned on.
	String contentUnavailable;

	///  The space's cuts of the content search (issue #302), which a query stating none of its own is
	///  answered with. Always answered. On a write, absent (what an app that does not know them
	///  sends) leaves the space's cuts as they are.
	ContentThresholds? thresholds;

	///  The space's cut of its bursts (issue #315), which the stacks of its albums
	///  ({@link AlbumInfo#stacks}) are computed with. Always answered. On a write, absent (what an
	///  app that does not know it sends) leaves the space's cut as it is.
	BurstThreshold? burst;

	/// Creates a SpaceSettings.
	SpaceSettings({
			this.name = "", 
			this.anonymous = AnonymousAccess.none, 
			this.anonymousFixed = "", 
			this.faces = false, 
			this.facesUnavailable = "", 
			this.mapUrl = "", 
			this.defaultMapUrl = "", 
			this.timeZone = "", 
			this.serverTimeZone = "", 
			this.inbox = "", 
			this.inboxFixed = "", 
			this.content = ContentSwitch.keep, 
			this.contentUnavailable = "", 
			this.thresholds, 
			this.burst, 
	});

	/// Parses a SpaceSettings from a string source.
	static SpaceSettings? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a SpaceSettings instance from the given reader.
	static SpaceSettings read(JsonReader json) {
		SpaceSettings result = SpaceSettings();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "SpaceSettings";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "name": {
				name = json.expectString();
				break;
			}
			case "anonymous": {
				anonymous = readAnonymousAccess(json);
				break;
			}
			case "anonymousFixed": {
				anonymousFixed = json.expectString();
				break;
			}
			case "faces": {
				faces = json.expectBool();
				break;
			}
			case "facesUnavailable": {
				facesUnavailable = json.expectString();
				break;
			}
			case "mapUrl": {
				mapUrl = json.expectString();
				break;
			}
			case "defaultMapUrl": {
				defaultMapUrl = json.expectString();
				break;
			}
			case "timeZone": {
				timeZone = json.expectString();
				break;
			}
			case "serverTimeZone": {
				serverTimeZone = json.expectString();
				break;
			}
			case "inbox": {
				inbox = json.expectString();
				break;
			}
			case "inboxFixed": {
				inboxFixed = json.expectString();
				break;
			}
			case "content": {
				content = readContentSwitch(json);
				break;
			}
			case "contentUnavailable": {
				contentUnavailable = json.expectString();
				break;
			}
			case "thresholds": {
				thresholds = json.tryNull() ? null : ContentThresholds.read(json);
				break;
			}
			case "burst": {
				burst = json.tryNull() ? null : BurstThreshold.read(json);
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("name");
		json.addString(name);

		json.addKey("anonymous");
		writeAnonymousAccess(json, anonymous);

		json.addKey("anonymousFixed");
		json.addString(anonymousFixed);

		json.addKey("faces");
		json.addBool(faces);

		json.addKey("facesUnavailable");
		json.addString(facesUnavailable);

		json.addKey("mapUrl");
		json.addString(mapUrl);

		json.addKey("defaultMapUrl");
		json.addString(defaultMapUrl);

		json.addKey("timeZone");
		json.addString(timeZone);

		json.addKey("serverTimeZone");
		json.addString(serverTimeZone);

		json.addKey("inbox");
		json.addString(inbox);

		json.addKey("inboxFixed");
		json.addString(inboxFixed);

		json.addKey("content");
		writeContentSwitch(json, content);

		json.addKey("contentUnavailable");
		json.addString(contentUnavailable);

		var _thresholds = thresholds;
		if (_thresholds != null) {
			json.addKey("thresholds");
			_thresholds.writeContent(json);
		}

		var _burst = burst;
		if (_burst != null) {
			json.addKey("burst");
			_burst.writeContent(json);
		}
	}

}

///  The cut of the bursts of a space, see {@link SpaceSettings#burst} and issue #315: stored in its
///  <code>space.json</code> as <code>burstThreshold</code>.
class BurstThreshold extends _JsonObject {
	///  The cosine of their pictures' vectors at or above which two photographs taken one after the
	///  other are one burst, between <code>0.5</code> and <code>1</code>; <code>0</code> for
	///  {@link #defaultCut}.
	double cut;

	///  <em>Answered:</em> the server's built-in cut of the bursts, which a {@link #cut} of <code>0</code> means.
	double defaultCut;

	/// Creates a BurstThreshold.
	BurstThreshold({
			this.cut = 0.0, 
			this.defaultCut = 0.0, 
	});

	/// Parses a BurstThreshold from a string source.
	static BurstThreshold? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a BurstThreshold instance from the given reader.
	static BurstThreshold read(JsonReader json) {
		BurstThreshold result = BurstThreshold();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "BurstThreshold";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "cut": {
				cut = json.expectDouble();
				break;
			}
			case "defaultCut": {
				defaultCut = json.expectDouble();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("cut");
		json.addNumber(cut);

		json.addKey("defaultCut");
		json.addNumber(defaultCut);
	}

}

///  The cuts of the content search of a space, see {@link SpaceSettings#thresholds} and issue #302:
///  stored in its <code>space.json</code> as <code>contentThreshold</code> and
///  <code>similarThreshold</code>.
class ContentThresholds extends _JsonObject {
	///  The score below which a search by a text ({@link SearchContent}) answers no photograph,
	///  between <code>0</code> and <code>1</code>; <code>0</code> for {@link #defaultText}.
	double text;

	///  The cosine below which "More like this" ({@link SearchSimilar}) answers no photograph,
	///  between <code>0</code> and <code>1</code>; <code>0</code> for {@link #defaultSimilar}.
	double similar;

	///  <em>Answered:</em> the server's built-in cut of a search by a text, which a {@link #text} of <code>0</code> means.
	double defaultText;

	///  <em>Answered:</em> the server's built-in cut of "More like this", which a {@link #similar} of <code>0</code> means.
	double defaultSimilar;

	/// Creates a ContentThresholds.
	ContentThresholds({
			this.text = 0.0, 
			this.similar = 0.0, 
			this.defaultText = 0.0, 
			this.defaultSimilar = 0.0, 
	});

	/// Parses a ContentThresholds from a string source.
	static ContentThresholds? fromString(String source) {
		return read(JsonReader.fromString(source));
	}

	/// Reads a ContentThresholds instance from the given reader.
	static ContentThresholds read(JsonReader json) {
		ContentThresholds result = ContentThresholds();
		result._readContent(json);
		return result;
	}

	@override
	String _jsonType() => "ContentThresholds";

	@override
	void _readProperty(String key, JsonReader json) {
		switch (key) {
			case "text": {
				text = json.expectDouble();
				break;
			}
			case "similar": {
				similar = json.expectDouble();
				break;
			}
			case "defaultText": {
				defaultText = json.expectDouble();
				break;
			}
			case "defaultSimilar": {
				defaultSimilar = json.expectDouble();
				break;
			}
			default: super._readProperty(key, json);
		}
	}

	@override
	void _writeProperties(JsonSink json) {
		super._writeProperties(json);

		json.addKey("text");
		json.addNumber(text);

		json.addKey("similar");
		json.addNumber(similar);

		json.addKey("defaultText");
		json.addNumber(defaultText);

		json.addKey("defaultSimilar");
		json.addNumber(defaultSimilar);
	}

}

///  The content search of a space, see {@link SpaceSettings#content}.
enum ContentSwitch {
	///  Nothing said: what a write of an app that does not know the switch carries, and what an
	///  answer of a server that has none reads. The first constant, so that an unknown value keeps
	///  what the space says.
	keep,
	///  No photo of the space is described; nothing is sent to the embedder.
	off,
	///  Every photo of the space is described in the background, see issue #257.
	on,
}

/// Writes a value of ContentSwitch to a JSON stream.
void writeContentSwitch(JsonSink json, ContentSwitch value) {
	switch (value) {
		case ContentSwitch.keep: json.addString("KEEP"); break;
		case ContentSwitch.off: json.addString("OFF"); break;
		case ContentSwitch.on: json.addString("ON"); break;
		default: throw ("No such literal: " + value.name);
	}
}

/// Reads a value of ContentSwitch from a JSON stream.
ContentSwitch readContentSwitch(JsonReader json) {
	switch (json.expectString()) {
		case "KEEP": return ContentSwitch.keep;
		case "OFF": return ContentSwitch.off;
		case "ON": return ContentSwitch.on;
		default: return ContentSwitch.keep;
	}
}

///  Who sees a space without signing in, see {@link SpaceSettings#anonymous}.
enum AnonymousAccess {
	///  Nobody sees anything without signing in; the first constant, and what an unknown value reads.
	none,
	///  A visitor sees the public photos, and changes nothing.
	public,
}

/// Writes a value of AnonymousAccess to a JSON stream.
void writeAnonymousAccess(JsonSink json, AnonymousAccess value) {
	switch (value) {
		case AnonymousAccess.none: json.addString("NONE"); break;
		case AnonymousAccess.public: json.addString("PUBLIC"); break;
		default: throw ("No such literal: " + value.name);
	}
}

/// Reads a value of AnonymousAccess from a JSON stream.
AnonymousAccess readAnonymousAccess(JsonReader json) {
	switch (json.expectString()) {
		case "NONE": return AnonymousAccess.none;
		case "PUBLIC": return AnonymousAccess.public;
		default: return AnonymousAccess.none;
	}
}

