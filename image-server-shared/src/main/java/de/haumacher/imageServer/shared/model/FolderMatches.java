package de.haumacher.imageServer.shared.model;

/**
 * The folders below a folder that match what was typed into the folder picker's search field, see
 * issue #261 and <code>&lt;folder&gt;/?type=folders&amp;q=&lt;text&gt;</code>.
 *
 * <p>
 * Answered from what the server knows of every folder without opening an image &mdash; the
 * sidecar, the folder name and what the background recorded &mdash;, limited to the folders the
 * caller may see. Derived on every request, never stored.
 * </p>
 */
public class FolderMatches extends de.haumacher.msgbuf.data.AbstractDataObject {

	/**
	 * Creates a {@link de.haumacher.imageServer.shared.model.FolderMatches} instance.
	 */
	public static de.haumacher.imageServer.shared.model.FolderMatches create() {
		return new de.haumacher.imageServer.shared.model.FolderMatches();
	}

	/** Identifier for the {@link de.haumacher.imageServer.shared.model.FolderMatches} type in JSON format. */
	public static final String FOLDER_MATCHES__TYPE = "FolderMatches";

	/** @see #getFolders() */
	private static final String FOLDERS__PROP = "folders";

	/** @see #isMore() */
	private static final String MORE__PROP = "more";

	/** @see #getListing() */
	private static final String LISTING__PROP = "listing";

	private final java.util.List<de.haumacher.imageServer.shared.model.FolderMatch> _folders = new java.util.ArrayList<>();

	private boolean _more = false;

	private de.haumacher.imageServer.shared.model.ListingInfo _listing = null;

	/**
	 * Creates a {@link FolderMatches} instance.
	 *
	 * @see de.haumacher.imageServer.shared.model.FolderMatches#create()
	 */
	protected FolderMatches() {
		super();
	}

	/**
	 * The matching folders, the best first, at most as many as were asked for.
	 */
	public final java.util.List<de.haumacher.imageServer.shared.model.FolderMatch> getFolders() {
		return _folders;
	}

	/**
	 * @see #getFolders()
	 */
	public de.haumacher.imageServer.shared.model.FolderMatches setFolders(java.util.List<? extends de.haumacher.imageServer.shared.model.FolderMatch> value) {
		internalSetFolders(value);
		return this;
	}

	/** Internal setter for {@link #getFolders()} without chain call utility. */
	protected final void internalSetFolders(java.util.List<? extends de.haumacher.imageServer.shared.model.FolderMatch> value) {
		if (value == null) throw new IllegalArgumentException("Property 'folders' cannot be null.");
		_folders.clear();
		_folders.addAll(value);
	}

	/**
	 * Adds a value to the {@link #getFolders()} list.
	 */
	public de.haumacher.imageServer.shared.model.FolderMatches addFolder(de.haumacher.imageServer.shared.model.FolderMatch value) {
		internalAddFolder(value);
		return this;
	}

	/** Implementation of {@link #addFolder(de.haumacher.imageServer.shared.model.FolderMatch)} without chain call utility. */
	protected final void internalAddFolder(de.haumacher.imageServer.shared.model.FolderMatch value) {
		_folders.add(value);
	}

	/**
	 * Removes a value from the {@link #getFolders()} list.
	 */
	public final void removeFolder(de.haumacher.imageServer.shared.model.FolderMatch value) {
		_folders.remove(value);
	}

	/**
	 * Whether more folders matched than {@link #getFolders()} holds.
	 */
	public final boolean isMore() {
		return _more;
	}

	/**
	 * @see #isMore()
	 */
	public de.haumacher.imageServer.shared.model.FolderMatches setMore(boolean value) {
		internalSetMore(value);
		return this;
	}

	/** Internal setter for {@link #isMore()} without chain call utility. */
	protected final void internalSetMore(boolean value) {
		_more = value;
	}

	/**
	 * The listing of the folder the first of {@link #getFolders()} lies in, exactly as
	 * <code>&lt;that folder&gt;/?type=json</code> answers it the caller: only with
	 * <code>&amp;near=</code>, so that the picker of a move shows the album it suggests after one
	 * request, see issue #329.
	 *
	 * <p>
	 * Missing where nothing was found, where that request would refuse the folder or answer no
	 * listing, and from a server before issue #329: the app then asks for the folder itself.
	 * </p>
	 */
	public final de.haumacher.imageServer.shared.model.ListingInfo getListing() {
		return _listing;
	}

	/**
	 * @see #getListing()
	 */
	public de.haumacher.imageServer.shared.model.FolderMatches setListing(de.haumacher.imageServer.shared.model.ListingInfo value) {
		internalSetListing(value);
		return this;
	}

	/** Internal setter for {@link #getListing()} without chain call utility. */
	protected final void internalSetListing(de.haumacher.imageServer.shared.model.ListingInfo value) {
		_listing = value;
	}

	/**
	 * Checks, whether {@link #getListing()} has a value.
	 */
	public final boolean hasListing() {
		return _listing != null;
	}

	/** Reads a new instance from the given reader. */
	public static de.haumacher.imageServer.shared.model.FolderMatches readFolderMatches(de.haumacher.msgbuf.json.JsonReader in) throws java.io.IOException {
		de.haumacher.imageServer.shared.model.FolderMatches result = new de.haumacher.imageServer.shared.model.FolderMatches();
		result.readContent(in);
		return result;
	}

	@Override
	public final void writeTo(de.haumacher.msgbuf.json.JsonWriter out) throws java.io.IOException {
		writeContent(out);
	}

	@Override
	protected void writeFields(de.haumacher.msgbuf.json.JsonWriter out) throws java.io.IOException {
		super.writeFields(out);
		out.name(FOLDERS__PROP);
		out.beginArray();
		for (de.haumacher.imageServer.shared.model.FolderMatch x : getFolders()) {
			x.writeTo(out);
		}
		out.endArray();
		out.name(MORE__PROP);
		out.value(isMore());
		if (hasListing()) {
			out.name(LISTING__PROP);
			getListing().writeContent(out);
		}
	}

	@Override
	protected void readField(de.haumacher.msgbuf.json.JsonReader in, String field) throws java.io.IOException {
		switch (field) {
			case FOLDERS__PROP: {
				in.beginArray();
				while (in.hasNext()) {
					addFolder(de.haumacher.imageServer.shared.model.FolderMatch.readFolderMatch(in));
				}
				in.endArray();
			}
			break;
			case MORE__PROP: setMore(in.nextBoolean()); break;
			case LISTING__PROP: setListing(de.haumacher.imageServer.shared.model.ListingInfo.readListingInfo(in)); break;
			default: super.readField(in, field);
		}
	}

}
