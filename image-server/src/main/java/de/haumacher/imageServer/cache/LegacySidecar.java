/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer.cache;

import de.haumacher.imageServer.Inboxes;
import de.haumacher.imageServer.shared.model.AlbumInfo;
import de.haumacher.imageServer.shared.model.AlbumPart;
import de.haumacher.imageServer.shared.model.FolderResource;
import de.haumacher.imageServer.shared.model.ImageGroup;
import de.haumacher.imageServer.shared.model.ImageKind;
import de.haumacher.imageServer.shared.model.ImagePart;
import de.haumacher.imageServer.shared.model.ListingInfo;
import de.haumacher.imageServer.shared.model.ThumbnailInfo;
import de.haumacher.msgbuf.json.JsonReader;
import de.haumacher.msgbuf.json.JsonToken;
import de.haumacher.msgbuf.server.io.ReaderAdapter;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.math.BigDecimal;
import java.nio.charset.StandardCharsets;
import java.nio.file.FileAlreadyExistsException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.logging.Level;
import java.util.logging.Logger;

/**
 * The reader of the forms an <code>index.json</code> had before the typed form
 * (<code>["AlbumInfo", {&hellip;}]</code>), see issue #336 and <code>faq/old-index-forms.md</code>.
 *
 * <p>
 * Every old form is a JSON object. It is recognised by its fields and turned, in memory, into
 * today's album or folder; nothing is written by reading. The first save of the folder keeps the old
 * file beside the new one, see {@link #replace(File, File)}. A field the reader of its day did not
 * know is skipped (and logged), as that reader skipped it; a known field of the wrong type refuses
 * the file, as that reader did.
 * </p>
 */
final class LegacySidecar {

	private static final Logger LOG = Logger.getLogger(LegacySidecar.class.getName());

	/** The name the first save keeps an old-form file under. */
	static final String KEPT_NAME = "index.json.old";

	/** The forms an old <code>index.json</code> is recognised as. */
	enum Form {
		/** VAlbum 1 of 2016, the predecessor: a list of images, each a cache of its file. */
		VALBUM_1("form 0, VAlbum 1 of 2016"),

		/** Album properties of 2020/2021 (<code>bf3db6e</code>, <code>65162bc</code>, <code>027aa4a</code>). */
		PROPERTIES("form 1, album properties of 2020-2021"),

		/** A whole album as a plain object of 2021-09 (<code>3045d44</code> to <code>9e9c3e7</code>). */
		ALBUM("form 2, a whole album as a plain object of 2021"),

		/** A folder's entry, <code>FolderInfo</code> (<code>3045d44</code> to <code>7fd23ee^</code>). */
		FOLDER_ENTRY("form 3, a folder's entry of 2021-2023");

		private final String _label;

		Form(String label) {
			_label = label;
		}

		@Override
		public String toString() {
			return _label;
		}
	}

	/** What an old file was read as. */
	static final class Upgrade {
		private final FolderResource _resource;

		private final Form _form;

		private final List<String> _leftOut;

		Upgrade(FolderResource resource, Form form, List<String> leftOut) {
			_resource = resource;
			_form = form;
			_leftOut = leftOut;
		}

		/** Today's album or folder. */
		FolderResource resource() {
			return _resource;
		}

		/** The form recognised. */
		Form form() {
			return _form;
		}

		/** What the file says and today's album does not take, one entry each. */
		List<String> leftOut() {
			return _leftOut;
		}
	}

	/** What {@link #read(File, JsonReader)} answers for an object of none of the old forms. */
	static final Upgrade UNKNOWN = new Upgrade(null, null, List.of());

	// --- The fields of each form, from the readers of their day. ---

	/** The fields only form 1 has. */
	private static final Set<String> PROPERTIES_ONLY = Set.of("sub-title", "index-picture");

	/** The fields of form 2 and 3 that form 1 does not have. */
	private static final Set<String> CAMEL_ONLY = Set.of("name", "subTitle", "indexPicture", "depth");

	/** The fields of an image of form 0 that no image of form 2 has. */
	private static final Set<String> VALBUM_1_IMAGE_ONLY = Set.of("lastModified", "dim", "orientation", "dateTaken", "crop");

	/**
	 * The fields of an image of form 2 (<code>ImageInfo</code> of 3045d44 and fb6e193,
	 * <code>ImagePart</code> of 6719167) that no image of form 0 has.
	 */
	private static final Set<String> ALBUM_IMAGE_ONLY = Set.of("kind", "date", "width", "height", "rating", "comment",
		"depth", "previous", "next", "home", "end");

	/**
	 * Navigation of the readers of 2021 (depth on <code>Resource</code>, the links to the
	 * neighbours), derived on every read and never anybody's statement.
	 */
	private static final Set<String> NAVIGATION = Set.of("depth", "previous", "next", "home", "end");

	/** The folders whose upgrade was logged, with the stamp of the file logged. */
	private static final Map<String, String> LOGGED = new ConcurrentHashMap<>();

	private LegacySidecar() {
		// Static only.
	}

	/**
	 * Reads the object the given reader stands before as an old form.
	 *
	 * @param dir
	 *        The folder of the file: whether it holds photographs decides what a form 1 or 3
	 *        object is.
	 * @return The upgrade, {@link #UNKNOWN} for an object of none of the old forms.
	 * @throws IOException
	 *         Where the file is broken, a known field has the wrong type, or the fields of two forms
	 *         are mixed.
	 */
	static Upgrade read(File dir, JsonReader json) throws IOException {
		@SuppressWarnings("unchecked")
		Map<String, Object> top = (Map<String, Object>) parse(json);
		Form form = decide(top);
		if (form == null) {
			return UNKNOWN;
		}
		Mapping mapping = new Mapping();
		FolderResource resource;
		switch (form) {
			case VALBUM_1:
				resource = mapping.valbum1(top);
				break;
			case ALBUM:
				resource = mapping.album(top);
				break;
			case PROPERTIES:
			case FOLDER_ENTRY:
				resource = mapping.properties(dir, top, form);
				break;
			default:
				throw new AssertionError(form);
		}
		return new Upgrade(resource, form, mapping._leftOut);
	}

	/**
	 * Logs the given upgrade of the given folder, once per folder and file: the INFO line naming
	 * the form, a WARNING for each value left out.
	 */
	static void report(File dir, File indexFile, Upgrade upgrade) {
		// What a form 1 or 3 object is depends on what the folder holds: read as the other, it is
		// logged again.
		String stamp = indexFile.lastModified() + ":" + indexFile.length() + ":"
			+ upgrade.resource().getClass().getSimpleName();
		String previous = LOGGED.put(dir.getAbsolutePath(), stamp);
		if (stamp.equals(previous)) {
			return;
		}
		LOG.info("Reading the index.json of '" + dir.getAbsolutePath() + "' written in an old form (" + upgrade.form()
			+ "); the first save writes today's form and keeps the old file as " + KEPT_NAME + ".");
		for (String value : upgrade.leftOut()) {
			LOG.warning("Left out of the index.json of '" + dir.getAbsolutePath() + "': " + value);
		}
	}

	/**
	 * Whether the given <code>index.json</code> is of an old form: a JSON object. Only the first
	 * token is read.
	 */
	static boolean isOldForm(File indexFile) {
		try (InputStream in = Files.newInputStream(indexFile.toPath())) {
			JsonReader json = new JsonReader(new ReaderAdapter(new InputStreamReader(in, StandardCharsets.UTF_8)));
			return json.peek() == JsonToken.BEGIN_OBJECT;
		} catch (IOException | RuntimeException ex) {
			return false;
		}
	}

	/**
	 * Puts the new sidecar written to the given temporary file in place of the old-form
	 * <code>index.json</code>, keeping the old file as {@link #KEPT_NAME} (where that name is taken:
	 * <code>index.json.old.&lt;lastModified&gt;</code>).
	 *
	 * <p>
	 * The old file is kept under its new name by a hard link before the new one replaces it by an
	 * atomic rename, so that there is an <code>index.json</code> at every moment: a failure (or a
	 * crash) before the rename leaves the old file as it was. Where the file system has no hard
	 * links, the old file is renamed and the new one renamed after it, the sequence of every other
	 * save. A failed save removes its temporary file and the link it made, and is reported.
	 * </p>
	 */
	static void replace(File tmpFile, File indexFile) throws IOException {
		File dir = indexFile.getParentFile();
		Path index = indexFile.toPath();
		Path tmp = tmpFile.toPath();
		File keepFile = new File(dir, KEPT_NAME);
		if (Files.exists(keepFile.toPath(), java.nio.file.LinkOption.NOFOLLOW_LINKS)) {
			keepFile = new File(dir, KEPT_NAME + "." + indexFile.lastModified());
		}
		Path keep = keepFile.toPath();
		boolean linked;
		try {
			try {
				Files.createLink(keep, index);
				linked = true;
			} catch (FileAlreadyExistsException ex) {
				throw ex;
			} catch (IOException | UnsupportedOperationException ex) {
				// No hard links here: the sequence of every other save.
				linked = false;
			}
			if (linked) {
				try {
					Files.move(tmp, index, StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
				} catch (IOException | RuntimeException ex) {
					// The old file is still index.json: the link is taken back.
					if (Files.isSameFile(keep, index)) {
						Files.deleteIfExists(keep);
					}
					throw ex;
				}
			} else {
				// Without REPLACE_EXISTING: never over a file of that name.
				Files.move(index, keep);
				try {
					Files.move(tmp, index, StandardCopyOption.ATOMIC_MOVE);
				} catch (IOException | RuntimeException ex) {
					Files.move(keep, index);
					throw ex;
				}
			}
		} catch (IOException | RuntimeException ex) {
			Files.deleteIfExists(tmp);
			LOG.log(Level.WARNING, "Cannot write today's form over the old index.json of '" + dir.getAbsolutePath()
				+ "', it stays as it is: " + ex, ex);
			throw ex;
		}
		LOG.info("Wrote today's form of the index.json of '" + dir.getAbsolutePath() + "', the old file is kept as "
			+ keepFile.getName() + ".");
	}

	// --- Deciding the form. ---

	/**
	 * The form of the given object, <code>null</code> for none.
	 *
	 * @throws IOException
	 *         Where the fields of two forms are mixed, or the list of images is no list.
	 */
	private static Form decide(Map<String, Object> top) throws IOException {
		boolean images = top.containsKey("images");
		boolean parts = top.containsKey("parts");
		if (images && parts) {
			throw mixed("images", "parts");
		}
		if (parts) {
			list(top.get("parts"), "$.parts");
			return Form.ALBUM;
		}
		if (images) {
			List<Object> list = list(top.get("images"), "$.images");
			boolean typed = false;
			String plain = null;
			String valbum1 = null;
			String album = null;
			for (int n = 0, cnt = list.size(); n < cnt; n++) {
				Object element = list.get(n);
				String path = "$.images[" + n + "]";
				if (element instanceof List) {
					typed = true;
				} else if (element instanceof Map) {
					plain = path;
					for (String field : object(element, path).keySet()) {
						if (VALBUM_1_IMAGE_ONLY.contains(field)) {
							valbum1 = path + "." + field;
						} else if (ALBUM_IMAGE_ONLY.contains(field)) {
							album = path + "." + field;
						}
					}
				} else {
					throw wrongType("BEGIN_OBJECT", element, path);
				}
			}
			if (typed && plain != null) {
				throw new IOException("it mixes images of two old forms (" + plain + " is an object, others are lists)");
			}
			if (typed) {
				return Form.ALBUM;
			}
			if (valbum1 != null && album != null) {
				throw mixed(valbum1, album);
			}
			if (valbum1 != null) {
				return Form.VALBUM_1;
			}
			if (album != null) {
				return Form.ALBUM;
			}
			// Images by their names alone, or none: the album properties beside them say which.
			return containsAny(top, CAMEL_ONLY) ? Form.ALBUM : Form.VALBUM_1;
		}
		String properties = firstOf(top, PROPERTIES_ONLY);
		String camel = firstOf(top, CAMEL_ONLY);
		if (properties != null && camel != null) {
			throw mixed(properties, camel);
		}
		if (properties != null) {
			return Form.PROPERTIES;
		}
		if (camel != null) {
			return top.containsKey("depth") ? Form.ALBUM : Form.FOLDER_ENTRY;
		}
		if (top.containsKey("title")) {
			// A title alone: forms 1 and 3 read it alike.
			return Form.PROPERTIES;
		}
		return null;
	}

	private static IOException mixed(String one, String other) {
		return new IOException("it mixes the fields of two old forms (" + one + ", " + other + ")");
	}

	private static boolean containsAny(Map<String, Object> object, Set<String> fields) {
		return firstOf(object, fields) != null;
	}

	private static String firstOf(Map<String, Object> object, Set<String> fields) {
		for (String field : object.keySet()) {
			if (fields.contains(field)) {
				return field;
			}
		}
		return null;
	}

	// --- Mapping onto today's model. ---

	/** One mapping of a file: what it leaves out. */
	private static final class Mapping {

		final List<String> _leftOut = new ArrayList<>();

		/** Form 0: the order of the images, and every other value read from the files. */
		AlbumInfo valbum1(Map<String, Object> top) throws IOException {
			AlbumInfo album = AlbumInfo.create();
			for (Map.Entry<String, Object> field : top.entrySet()) {
				String name = field.getKey();
				String path = "$." + name;
				switch (name) {
					case "images":
						break;
					case "title":
						album.setTitle(text(field.getValue(), path));
						break;
					case "subTitle":
					case "sub-title":
						album.setSubTitle(text(field.getValue(), path));
						break;
					default:
						unknown(path, field.getValue());
				}
			}
			List<Object> images = list(top.get("images"), "$.images");
			Set<String> seen = new HashSet<>();
			for (int n = 0, cnt = images.size(); n < cnt; n++) {
				String path = "$.images[" + n + "]";
				Map<String, Object> image = object(images.get(n), path);
				String name = null;
				for (Map.Entry<String, Object> field : image.entrySet()) {
					String fieldPath = path + "." + field.getKey();
					Object value = field.getValue();
					switch (field.getKey()) {
						case "name":
							name = text(value, fieldPath);
							break;
						case "lastModified":
						case "dateTaken":
							// What the file says, read from the file again (issue #183 reads the
							// recording time differently since).
							if (value != NULL) {
								longValue(value, fieldPath);
							}
							break;
						case "dim":
							// The size of the file, read from the file again.
							if (value != NULL) {
								object(value, fieldPath);
							}
							break;
						case "orientation": {
							String orientation = value == NULL ? null : text(value, fieldPath);
							if (orientation != null && !"NORMAL".equals(orientation)) {
								// Whether VAlbum 1 stored the file's own EXIF orientation (which a
								// rendition applies anyway) or a turn of its author is not known:
								// taken over, it could turn the photograph twice.
								_leftOut.add(fieldPath + " = " + orientation
									+ " (an orientation of VAlbum 1 whose meaning is not known)");
							}
							break;
						}
						case "crop":
							if (value != NULL) {
								// The shape and the unit of a crop of VAlbum 1 are not known.
								_leftOut.add(fieldPath + " = " + json(value)
									+ " (a crop of VAlbum 1 whose shape is not known)");
							}
							break;
						default:
							unknown(fieldPath, value);
					}
				}
				if (name == null || name.isEmpty()) {
					_leftOut.add(path + " = " + json(image) + " (an image without a name)");
					continue;
				}
				if (!seen.add(name)) {
					_leftOut.add(path + ".name = " + name + " (listed twice, the first place is kept)");
					continue;
				}
				// No size in pixels: the loader takes kind, size, date and the rest from the
				// analysis of the file, see BrokenParts#adopt(ImagePart, ImagePart).
				album.addPart(ImagePart.create().setName(name));
			}
			return album;
		}

		/** Form 2: the album with what each image says, as that day's model carried it. */
		AlbumInfo album(Map<String, Object> top) throws IOException {
			AlbumInfo album = AlbumInfo.create();
			Set<String> seen = new HashSet<>();
			for (Map.Entry<String, Object> field : top.entrySet()) {
				String name = field.getKey();
				String path = "$." + name;
				Object value = field.getValue();
				switch (name) {
					case "title":
						album.setTitle(text(value, path));
						break;
					case "subTitle":
						album.setSubTitle(text(value, path));
						break;
					case "indexPicture":
						album.setIndexPicture(thumbnail(value, path));
						break;
					case "depth":
						if (value != NULL) {
							intValue(value, path);
						}
						break;
					case "images": {
						// A plain image each (3045d44), or a typed part each (fb6e193).
						List<Object> images = list(value, path);
						for (int n = 0, cnt = images.size(); n < cnt; n++) {
							Object element = images.get(n);
							String elementPath = path + "[" + n + "]";
							AlbumPart part = element instanceof List ? typedPart(element, elementPath, "ImageInfo", seen)
								: image(element, elementPath, seen);
							if (part != null) {
								album.addPart(part);
							}
						}
						break;
					}
					case "parts": {
						// A typed part each (6719167 to 9e9c3e7).
						List<Object> elements = list(value, path);
						for (int n = 0, cnt = elements.size(); n < cnt; n++) {
							AlbumPart part = typedPart(elements.get(n), path + "[" + n + "]", "ImagePart", seen);
							if (part != null) {
								album.addPart(part);
							}
						}
						break;
					}
					default:
						unknown(path, value);
				}
			}
			return album;
		}

		/**
		 * Forms 1 and 3: an album with these properties in a folder holding photographs, the
		 * folder's title and picture in a folder of folders.
		 */
		FolderResource properties(File dir, Map<String, Object> top, Form form) throws IOException {
			String title = null;
			String subTitle = null;
			ThumbnailInfo picture = null;
			String picturePath = null;
			for (Map.Entry<String, Object> field : top.entrySet()) {
				String name = field.getKey();
				String path = "$." + name;
				Object value = field.getValue();
				if (form == Form.PROPERTIES) {
					switch (name) {
						case "title":
							title = text(value, path);
							break;
						case "sub-title":
							subTitle = text(value, path);
							break;
						case "index-picture":
							// A name (65162bc), a ThumbnailInfo (027aa4a to 3011c9f).
							picture = value instanceof Map ? thumbnail(value, path) : picture(text(value, path));
							picturePath = path;
							break;
						default:
							unknown(path, value);
					}
				} else {
					switch (name) {
						case "name":
							// The folder's own name in that day's model, its name today.
							text(value, path);
							break;
						case "title":
							title = text(value, path);
							break;
						case "subTitle":
							subTitle = text(value, path);
							break;
						case "indexPicture":
							picture = thumbnail(value, path);
							picturePath = path;
							break;
						default:
							unknown(path, value);
					}
				}
			}
			if (!holdsFolders(dir)) {
				return AlbumInfo.create().setTitle(title).setSubTitle(subTitle).setIndexPicture(picture);
			}
			ListingInfo listing = ListingInfo.create().setTitle(title);
			if (subTitle != null && !subTitle.isEmpty()) {
				_leftOut.add(subTitleName(form) + " = " + subTitle + " (a folder of folders has no subtitle)");
			}
			if (picture != null) {
				// A folder of folders is shown by the picture of the child it names, see issue #110.
				String image = picture.getImage();
				int slash = image.indexOf('/');
				String child = slash < 0 ? image : image.substring(0, slash);
				if (!child.isEmpty() && new File(dir, child).isDirectory()) {
					listing.setIndex(child);
					if (slash >= 0 && slash < image.length() - 1 || picture.getScale() != 0 || picture.getTx() != 0
						|| picture.getTy() != 0) {
						_leftOut.add(picturePath + " = " + image + " (the folder is shown by the picture '" + child
							+ "' chose; the photograph and its framing are left out)");
					}
				} else {
					_leftOut.add(picturePath + " = " + image + " (no folder of this folder)");
				}
			}
			return listing;
		}

		private String subTitleName(Form form) {
			return form == Form.PROPERTIES ? "$.sub-title" : "$.subTitle";
		}

		/** A typed part of form 2: <code>[type, {&hellip;}]</code>. */
		private AlbumPart typedPart(Object element, String path, String imageType, Set<String> seen)
				throws IOException {
			List<Object> pair = list(element, path);
			if (pair.size() != 2) {
				throw new IOException("Expected a type and an object at path " + path);
			}
			String type = text(pair.get(0), path + "[0]");
			String objectPath = path + "[1]";
			if (imageType.equals(type)) {
				return image(pair.get(1), objectPath, seen);
			}
			if ("ImageGroup".equals(type)) {
				return group(pair.get(1), objectPath, seen);
			}
			throw new IOException("Unknown type '" + type + "' at path " + path + "[0]");
		}

		/** An <code>ImageGroup</code> of fb6e193 to 9e9c3e7. */
		private AlbumPart group(Object value, String path, Set<String> seen) throws IOException {
			Map<String, Object> object = object(value, path);
			ImageGroup group = ImageGroup.create();
			int representative = 0;
			for (Map.Entry<String, Object> field : object.entrySet()) {
				String fieldPath = path + "." + field.getKey();
				switch (field.getKey()) {
					case "representative":
						representative = intValue(field.getValue(), fieldPath);
						break;
					case "images": {
						List<Object> images = list(field.getValue(), fieldPath);
						for (int n = 0, cnt = images.size(); n < cnt; n++) {
							ImagePart image = image(images.get(n), fieldPath + "[" + n + "]", seen);
							if (image != null) {
								group.addImage(image);
							}
						}
						break;
					}
					case "depth":
						intValue(field.getValue(), fieldPath);
						break;
					default:
						unknown(fieldPath, field.getValue());
				}
			}
			if (group.getImages().isEmpty()) {
				return null;
			}
			group.setRepresentative(representative >= 0 && representative < group.getImages().size() ? representative : 0);
			return group;
		}

		/** An image of form 2: <code>ImageInfo</code> of 3045d44 and fb6e193, <code>ImagePart</code> of 6719167. */
		private ImagePart image(Object value, String path, Set<String> seen) throws IOException {
			Map<String, Object> object = object(value, path);
			ImagePart image = ImagePart.create();
			for (Map.Entry<String, Object> field : object.entrySet()) {
				String name = field.getKey();
				String fieldPath = path + "." + name;
				Object fieldValue = field.getValue();
				switch (name) {
					case "kind": {
						String kind = text(fieldValue, fieldPath);
						// The kinds of that day's model.
						if (!"IMAGE".equals(kind) && !"VIDEO".equals(kind)) {
							throw new IOException("Unknown kind '" + kind + "' at path " + fieldPath);
						}
						image.setKind(ImageKind.valueOf(kind));
						break;
					}
					case "name":
						image.setName(text(fieldValue, fieldPath));
						break;
					case "date":
						image.setDate(longValue(fieldValue, fieldPath));
						break;
					case "width":
						image.setWidth(intValue(fieldValue, fieldPath));
						break;
					case "height":
						image.setHeight(intValue(fieldValue, fieldPath));
						break;
					case "rating":
						image.setRating(intValue(fieldValue, fieldPath));
						break;
					case "comment": {
						String comment = text(fieldValue, fieldPath);
						if (comment != null) {
							image.setComment(comment);
						}
						break;
					}
					default:
						if (NAVIGATION.contains(name)) {
							if (fieldValue != NULL && "depth".equals(name)) {
								intValue(fieldValue, fieldPath);
							} else if (fieldValue != NULL) {
								text(fieldValue, fieldPath);
							}
						} else {
							unknown(fieldPath, fieldValue);
						}
				}
			}
			String name = image.getName();
			if (name == null || name.isEmpty()) {
				_leftOut.add(path + " = " + json(object) + " (an image without a name)");
				return null;
			}
			if (!seen.add(name)) {
				_leftOut.add(path + ".name = " + name + " (listed twice, the first place is kept)");
				return null;
			}
			return image;
		}

		/** A <code>ThumbnailInfo</code> of 027aa4a to 7fd23ee^: its framing kept as it is. */
		private ThumbnailInfo thumbnail(Object value, String path) throws IOException {
			if (value == NULL) {
				return null;
			}
			Map<String, Object> object = object(value, path);
			ThumbnailInfo result = ThumbnailInfo.create();
			String image = null;
			for (Map.Entry<String, Object> field : object.entrySet()) {
				String fieldPath = path + "." + field.getKey();
				switch (field.getKey()) {
					case "image":
						image = text(field.getValue(), fieldPath);
						break;
					case "scale":
						result.setScale(doubleValue(field.getValue(), fieldPath));
						break;
					case "tx":
						result.setTx(doubleValue(field.getValue(), fieldPath));
						break;
					case "ty":
						result.setTy(doubleValue(field.getValue(), fieldPath));
						break;
					default:
						unknown(fieldPath, field.getValue());
				}
			}
			if (image == null || image.isEmpty()) {
				return null;
			}
			return result.setImage(image);
		}

		/** An index picture given as a name (65162bc): the picture uncropped. */
		private ThumbnailInfo picture(String name) {
			return name == null || name.isEmpty() ? null : ThumbnailInfo.create().setImage(name);
		}

		private void unknown(String path, Object value) {
			_leftOut.add(path + " = " + json(value) + " (a field this form does not know)");
		}
	}

	/**
	 * Whether the given folder is a folder of folders, by the rule a folder without a sidecar is
	 * answered by, see <code>ResourceCache.Loader#loadDir(PathInfo)</code>.
	 */
	private static boolean holdsFolders(File dir) {
		AnalysisRecord record = AnalysisRecord.read(dir);
		return record != null && record.isEmpty() && !Inboxes.isInbox(dir);
	}

	// --- The JSON tree: maps, lists, strings, numbers (their literal), booleans, NULL. ---

	/** The JSON <code>null</code>. */
	static final Object NULL = new Object() {
		@Override
		public String toString() {
			return "null";
		}
	};

	/** A number, by its literal. */
	private static final class Num {
		final String _literal;

		Num(String literal) {
			_literal = literal;
		}

		@Override
		public String toString() {
			return _literal;
		}
	}

	private static Object parse(JsonReader json) throws IOException {
		JsonToken token = json.peek();
		switch (token) {
			case BEGIN_OBJECT: {
				Map<String, Object> result = new LinkedHashMap<>();
				json.beginObject();
				while (json.hasNext()) {
					String name = json.nextName();
					result.put(name, parse(json));
				}
				json.endObject();
				return result;
			}
			case BEGIN_ARRAY: {
				List<Object> result = new ArrayList<>();
				json.beginArray();
				while (json.hasNext()) {
					result.add(parse(json));
				}
				json.endArray();
				return result;
			}
			case STRING:
				return json.nextString();
			case NUMBER:
				return new Num(json.nextString());
			case BOOLEAN:
				return Boolean.valueOf(json.nextBoolean());
			case NULL:
				json.nextNull();
				return NULL;
			default:
				throw new IOException("Unexpected " + token + " at path " + json.getPath());
		}
	}

	private static String token(Object value) {
		if (value instanceof Map) {
			return "BEGIN_OBJECT";
		} else if (value instanceof List) {
			return "BEGIN_ARRAY";
		} else if (value instanceof String) {
			return "STRING";
		} else if (value instanceof Num) {
			return "NUMBER";
		} else if (value instanceof Boolean) {
			return "BOOLEAN";
		} else {
			return "NULL";
		}
	}

	private static IOException wrongType(String expected, Object value, String path) {
		return new IOException("Expected " + expected + " but was " + token(value) + " at path " + path);
	}

	@SuppressWarnings("unchecked")
	private static Map<String, Object> object(Object value, String path) throws IOException {
		if (!(value instanceof Map)) {
			throw wrongType("BEGIN_OBJECT", value, path);
		}
		return (Map<String, Object>) value;
	}

	@SuppressWarnings("unchecked")
	private static List<Object> list(Object value, String path) throws IOException {
		if (!(value instanceof List)) {
			throw wrongType("BEGIN_ARRAY", value, path);
		}
		return (List<Object>) value;
	}

	/** A string as the readers of the day read one: a number reads as its literal, null as none. */
	private static String text(Object value, String path) throws IOException {
		if (value instanceof String) {
			return (String) value;
		}
		if (value instanceof Num) {
			return value.toString();
		}
		if (value == NULL) {
			return null;
		}
		throw wrongType("a string", value, path);
	}

	/** A number as the readers of the day read one: a string holding a number reads as that number. */
	private static BigDecimal number(Object value, String path) throws IOException {
		String literal;
		if (value instanceof Num || value instanceof String) {
			literal = value.toString().strip();
		} else {
			throw wrongType("a number", value, path);
		}
		try {
			return new BigDecimal(literal);
		} catch (NumberFormatException ex) {
			throw new IOException("Expected a number but was '" + literal + "' at path " + path);
		}
	}

	private static long longValue(Object value, String path) throws IOException {
		try {
			return number(value, path).longValueExact();
		} catch (ArithmeticException ex) {
			throw new IOException("Expected a long but was " + value + " at path " + path);
		}
	}

	private static int intValue(Object value, String path) throws IOException {
		try {
			return number(value, path).intValueExact();
		} catch (ArithmeticException ex) {
			throw new IOException("Expected an int but was " + value + " at path " + path);
		}
	}

	private static double doubleValue(Object value, String path) throws IOException {
		double result = number(value, path).doubleValue();
		if (Double.isInfinite(result)) {
			throw new IOException("Expected a double but was " + value + " at path " + path);
		}
		return result;
	}

	/** The given value as JSON, for a log line. */
	private static String json(Object value) {
		StringBuilder result = new StringBuilder();
		json(result, value);
		return result.toString();
	}

	private static void json(StringBuilder out, Object value) {
		if (value instanceof Map) {
			out.append('{');
			boolean first = true;
			for (Map.Entry<?, ?> entry : ((Map<?, ?>) value).entrySet()) {
				if (!first) {
					out.append(',');
				}
				first = false;
				quote(out, entry.getKey().toString());
				out.append(':');
				json(out, entry.getValue());
			}
			out.append('}');
		} else if (value instanceof List) {
			out.append('[');
			boolean first = true;
			for (Object element : (List<?>) value) {
				if (!first) {
					out.append(',');
				}
				first = false;
				json(out, element);
			}
			out.append(']');
		} else if (value instanceof String) {
			quote(out, (String) value);
		} else {
			out.append(value);
		}
	}

	private static void quote(StringBuilder out, String text) {
		out.append('"');
		for (char c : text.toCharArray()) {
			if (c == '"' || c == '\\') {
				out.append('\\').append(c);
			} else if (c < 0x20) {
				out.append(String.format("\\u%04x", Integer.valueOf(c)));
			} else {
				out.append(c);
			}
		}
		out.append('"');
	}
}
