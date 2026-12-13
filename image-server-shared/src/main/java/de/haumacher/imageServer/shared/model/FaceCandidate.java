package de.haumacher.imageServer.shared.model;

/**
 * One guess who a face is, see {@link FaceInfo#getCandidates()}.
 */
public class FaceCandidate extends de.haumacher.msgbuf.data.AbstractDataObject {

	/**
	 * Creates a {@link de.haumacher.imageServer.shared.model.FaceCandidate} instance.
	 */
	public static de.haumacher.imageServer.shared.model.FaceCandidate create() {
		return new de.haumacher.imageServer.shared.model.FaceCandidate();
	}

	/** Identifier for the {@link de.haumacher.imageServer.shared.model.FaceCandidate} type in JSON format. */
	public static final String FACE_CANDIDATE__TYPE = "FaceCandidate";

	/** @see #getPerson() */
	private static final String PERSON__PROP = "person";

	private String _person = "";

	/**
	 * Creates a {@link FaceCandidate} instance.
	 *
	 * @see de.haumacher.imageServer.shared.model.FaceCandidate#create()
	 */
	protected FaceCandidate() {
		super();
	}

	/**
	 * The person, <code>id</code> of a {@link Person} of the space.
	 */
	public final String getPerson() {
		return _person;
	}

	/**
	 * @see #getPerson()
	 */
	public de.haumacher.imageServer.shared.model.FaceCandidate setPerson(String value) {
		internalSetPerson(value);
		return this;
	}

	/** Internal setter for {@link #getPerson()} without chain call utility. */
	protected final void internalSetPerson(String value) {
		_person = value;
	}

	/** Reads a new instance from the given reader. */
	public static de.haumacher.imageServer.shared.model.FaceCandidate readFaceCandidate(de.haumacher.msgbuf.json.JsonReader in) throws java.io.IOException {
		de.haumacher.imageServer.shared.model.FaceCandidate result = new de.haumacher.imageServer.shared.model.FaceCandidate();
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
		out.name(PERSON__PROP);
		out.value(getPerson());
	}

	@Override
	protected void readField(de.haumacher.msgbuf.json.JsonReader in, String field) throws java.io.IOException {
		switch (field) {
			case PERSON__PROP: setPerson(de.haumacher.msgbuf.json.JsonUtil.nextStringOptional(in)); break;
			default: super.readField(in, field);
		}
	}

}
