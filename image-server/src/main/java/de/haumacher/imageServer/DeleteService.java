/*
 * Copyright (c) 2026 Bernhard Haumacher et al. All Rights Reserved.
 */
package de.haumacher.imageServer;

import de.haumacher.imageServer.MoveService.MoveRefused;
import de.haumacher.imageServer.auth.Ratings;
import de.haumacher.imageServer.auth.UserStore;
import de.haumacher.imageServer.cache.ResourceCache;
import de.haumacher.imageServer.shared.model.AlbumInfo;
import de.haumacher.imageServer.shared.model.AlbumPart;
import de.haumacher.imageServer.shared.model.ImageGroup;
import de.haumacher.imageServer.shared.model.ImagePart;
import de.haumacher.imageServer.shared.model.MoveOutcome;
import de.haumacher.imageServer.shared.model.MoveResult;
import de.haumacher.imageServer.shared.model.Resource;
import de.haumacher.imageServer.shared.util.UpdateTransient;
import de.haumacher.imageServer.upload.DeletedPhotos;
import de.haumacher.imageServer.upload.HashCache;
import de.haumacher.util.servlet.Util;
import jakarta.servlet.http.HttpServletResponse;
import java.io.File;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.time.ZoneId;
import java.time.ZonedDateTime;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.logging.Level;
import java.util.logging.Logger;
import java.util.regex.Pattern;

/**
 * Deleting albums and folders, see issue #109.
 *
 * <p>
 * Deleting is a {@link MoveService move}, and the one the server already knows how to do: an album
 * that holds photographs is renamed — once, as a whole — into the {@value #TRASH_FOLDER} folder of
 * its space, where its sidecars, its hash cache and everything below it ride along by nature. The
 * server does not delete originals, and this endpoint is no exception: what leaves the tree is
 * still on the disk, and emptying the trash is the owner's act, exactly as it is for the
 * {@link MoveService#DUPLICATES_FOLDER duplicates}.
 * </p>
 *
 * <p>
 * A single photograph is deleted the same way and by the same mechanism (issue #131): it is moved
 * into <code>&lt;space&gt;/.valbum/trash/&lt;album&gt;/</code>, keeping its
 * {@link de.haumacher.imageServer.shared.model.ImagePart} and its hash entry, so that what was
 * thrown away lies in the trash beside the other photographs of the album it came from.
 * </p>
 *
 * <p>
 * The one thing that really is removed is a folder that holds <em>no picture at all</em> — no
 * image and no video anywhere below it, a photo rated &minus;2 counting as a picture like any
 * other, because the rating is a statement about a photograph, not about whether it exists. Such a
 * folder is empty in the only sense that matters, and moving it to the trash would ask the user to
 * empty the trash of nothing. Even then the deletion is a <em>name</em> rule and never "delete the
 * directory": every file below it must be one the server itself wrote (see {@link #removable}), or
 * nothing is removed and the folder goes to the trash after all. A file the album's own tooling
 * left there survives — in the trash, where its owner can find it.
 * </p>
 *
 * <p>
 * The one exception to "the server deletes only what it wrote" (issue #152): the one act that
 * removes a photograph from disk is an administrator's {@link #purge(PathInfo) purge} of the
 * photographs of an album rated &minus;2.
 * </p>
 *
 * @author <a href="mailto:haui@haumacher.de">Bernhard Haumacher</a>
 */
public class DeleteService {

	private static final Logger LOG = Logger.getLogger(DeleteService.class.getName());

	/**
	 * The folder below {@value UserStore#DIRECTORY_NAME} a deleted album is set aside in.
	 *
	 * <p>
	 * Below the <em>space</em>, like the {@link MoveService#DUPLICATES_FOLDER duplicates}: nothing
	 * crosses a space boundary since issue #82, and what one space throws away is no business of
	 * another. Nothing below {@value UserStore#DIRECTORY_NAME} is ever served, so a deleted album
	 * is gone from every listing the moment it is renamed.
	 * </p>
	 */
	public static final String TRASH_FOLDER = "trash";

	/** How the trash folder is named in a message shown to the user. */
	private static final String TRASH_PATH = UserStore.DIRECTORY_NAME + "/" + TRASH_FOLDER;

	/** The message an unreadable delete request is refused with. */
	public static final String DELETE_UNREADABLE = "The delete request cannot be read.";

	/** The message a delete in a folder that does not exist is refused with. */
	public static final String FOLDER_MISSING = "The folder to delete from does not exist.";

	/** The message a caller is refused with that may not change the folder. */
	public static final String EDIT_REFUSED = "You may not change the folder you are deleting from.";

	/**
	 * The message a share-link caller is refused with.
	 *
	 * <p>
	 * Not the generic "this link does not allow changes here": a link may well allow adding
	 * photos, and deleting an album is still none of its business.
	 * </p>
	 */
	public static final String SHARE_DELETE_REFUSED = "A share link cannot delete an album.";

	/**
	 * The message a caller is refused with that may not purge the trash of an album, see issue #152.
	 *
	 * <p>
	 * Purging deletes photographs from disk, so it is the administrator's act alone — a share link
	 * included in the refusal, whatever it allows.
	 * </p>
	 */
	public static final String PURGE_REFUSED = "Only an administrator may purge the trash of an album.";

	/** The message a purge is refused with when a trashed photograph is not a file of the album. */
	public static String purgeUnresolved(String name) {
		return "'" + name + "' is not a file of this album; nothing was purged.";
	}

	/** The message an entry the folder does not hold is refused with. */
	public static String notFound(String name) {
		return "'" + name + "' does not exist in this folder.";
	}

	/** The message an entry is refused with that is neither an album, a folder nor a photograph. */
	public static String notAnEntry(String name) {
		return "'" + name + "' is not an album, a folder or an image; it cannot be deleted.";
	}

	/** The message a name is refused with that the same request already asked to delete. */
	public static String namedTwice(String name) {
		return "'" + name + "' is named more than once in this request; it is deleted only once.";
	}

	/** The message the root of the space itself is refused with. */
	public static final String ROOT_REFUSED = "The top level of your library cannot be deleted.";

	/** What an entry that held no picture is reported with. */
	public static final String REMOVED = "Removed: it held no image.";

	/**
	 * What a photograph deleted by a {@link #purge(PathInfo) purge} is reported with, see issue
	 * #152: the "no new name" of {@link #REMOVED}, with a reason that is true of a photograph.
	 */
	public static final String PURGED = "Deleted from disk: it was rated as trash.";

	/** What an entry that went to the trash is reported with. */
	public static String trashed(String name) {
		return "Moved to the trash of the space ('" + TRASH_PATH + "') as '" + name + "'.";
	}

	/** The message an entry is reported with whose rename or removal failed. */
	public static String failed(String reason) {
		return "The delete failed: " + reason;
	}

	/** How a name clash in the trash is spelled: when it was thrown away, before the name. */
	static final DateTimeFormatter STAMP = DateTimeFormatter.ofPattern("yyyyMMdd-HHmmss");

	private final Path _spaceRoot;

	private final ResourceCache _cache;

	/**
	 * Creates a {@link DeleteService}.
	 *
	 * @param spaceRoot
	 *        The root folder of the caller's space, which holds its
	 *        {@value UserStore#DIRECTORY_NAME} and therefore its trash. In a server hosting one
	 *        space this is the base folder it was started with.
	 * @param cache
	 *        The cache that must forget what was deleted.
	 */
	public DeleteService(Path spaceRoot, ResourceCache cache) {
		this(spaceRoot, cache, null);
	}

	/**
	 * Creates a {@link DeleteService} that never deletes a photograph other albums reference, see
	 * {@link ReferencedOriginals} and issue #307.
	 *
	 * @param collections
	 *        The references of the space, <code>null</code> to delete as if there were none.
	 */
	public DeleteService(Path spaceRoot, ResourceCache cache, PhotoCollections collections) {
		_spaceRoot = spaceRoot;
		_cache = cache;
		_originals = collections == null ? null : new ReferencedOriginals(spaceRoot, cache, collections);
	}

	/** What keeps a referenced photograph out of the trash, <code>null</code> for nothing. */
	private final ReferencedOriginals _originals;

	/** What remembers the deleted contents, <code>null</code> for nothing. */
	private DeletedPhotos _deleted;

	/** Has the given memory of the space told what is deleted, see issue #352. */
	public DeleteService remembering(DeletedPhotos deleted) {
		_deleted = deleted;
		return this;
	}

	/** The folder the given space sets deleted albums and photographs aside in. */
	public static File trashFolder(Path spaceRoot) {
		return spaceRoot.resolve(UserStore.DIRECTORY_NAME).resolve(TRASH_FOLDER).toFile();
	}

	/**
	 * Deletes the named entries of the given folder.
	 *
	 * <p>
	 * One {@link MoveOutcome} per requested name, in the order they were asked for, exactly as a
	 * move answers: {@link MoveOutcome#getNewName()} is the name the entry now carries in the
	 * trash, or the empty string when it was removed for good, and
	 * {@link MoveOutcome#getMessage()} says which of the two happened — or why nothing happened.
	 * A name that cannot be deleted refuses only itself.
	 * </p>
	 *
	 * @param folder
	 *        The folder the entries live in.
	 * @param names
	 *        The names of the entries to delete.
	 * @throws MoveRefused
	 *         If the request as a whole is impossible.
	 */
	public MoveResult delete(PathInfo folder, List<String> names) throws MoveRefused, IOException {
		return delete(folder, names, false);
	}

	/**
	 * {@link #delete(PathInfo, List)}, or what it would do, see issue #307.
	 *
	 * <p>
	 * A photograph another album references is never deleted into nothing: it moves into the album
	 * of its oldest reference instead, see {@link ReferencedOriginals}, and its outcome names where
	 * it went ({@link MoveOutcome#getKept()}), as does the outcome of an album that held such
	 * photographs. A dry run changes nothing and answers, per name, exactly those
	 * {@link MoveOutcome#getKept() kept} photographs and the refusals the delete would answer; its
	 * {@link MoveOutcome#getNewName()} and the message of an entry that would be deleted stay empty.
	 * </p>
	 *
	 * @param dryRun
	 *        Whether to answer what would happen and do nothing.
	 */
	public MoveResult delete(PathInfo folder, List<String> names, boolean dryRun) throws MoveRefused, IOException {
		File dir = folder.toFile();
		if (!dir.isDirectory()) {
			throw new MoveRefused(HttpServletResponse.SC_NOT_FOUND, FOLDER_MISSING);
		}
		// What is deleted from a folder is deleted from its sidecar, which is never written over
		// where it cannot be read, see issue #254: refused before anything moves.
		ResourceCache.checkSidecar(dir);

		MoveOutcome[] outcomes = new MoveOutcome[names.size()];
		List<String> images = new ArrayList<>();
		Set<String> seen = new HashSet<>();

		// What would leave the library, and which of it other albums still show, before anything
		// moves, see issue #307.
		List<ReferencedOriginals.Doomed> doomed = new ArrayList<>();
		List<PathInfo> goingAway = new ArrayList<>();
		Map<String, Integer> slots = new HashMap<>();
		for (int n = 0, size = names.size(); n < size; n++) {
			String name = names.get(n);
			if (!seen.add(name)) {
				outcomes[n] = outcome(name, "", namedTwice(name));
				continue;
			}
			String refusal = refuse(dir, name);
			if (refusal != null) {
				outcomes[n] = outcome(name, "", refusal);
				continue;
			}
			slots.put(name, Integer.valueOf(n));
			if (_originals == null) {
				continue;
			}
			File entry = new File(dir, name);
			if (entry.isDirectory()) {
				goingAway.add(folder.child(name));
				ReferencedOriginals.photosBelow(folder.child(name), name + "/", doomed);
			} else {
				ReferencedOriginals.Doomed photo = ReferencedOriginals.photo(folder, name, name);
				if (photo != null) {
					doomed.add(photo);
				}
			}
		}
		ReferencedOriginals.Plan plan =
			_originals == null ? new ReferencedOriginals.Plan() : _originals.plan(doomed, goingAway);

		// The kept photographs by the name of the request they belong to.
		Map<String, List<de.haumacher.imageServer.shared.model.KeptPhoto>> kept = new HashMap<>();
		Map<String, String> keptTitles = new HashMap<>();
		if (dryRun) {
			for (ReferencedOriginals.Receiver receiver : plan.receivers()) {
				de.haumacher.imageServer.shared.model.KeptPhoto expected = receiver.expected();
				kept.computeIfAbsent(entryOf(expected.getPhoto()), x -> new ArrayList<>()).add(expected);
			}
			MoveResult result = MoveResult.create();
			for (int n = 0, size = names.size(); n < size; n++) {
				MoveOutcome planned = outcomes[n] != null ? outcomes[n] : outcome(names.get(n), "", "");
				if (outcomes[n] == null) {
					List<de.haumacher.imageServer.shared.model.KeptPhoto> photos = kept.get(names.get(n));
					if (photos != null) {
						planned.setKept(photos);
					}
				}
				result.addOutcome(planned);
			}
			return result;
		}

		boolean changed = false;
		try {
			if (!plan.isEmpty()) {
				changed = true;
				try {
					for (de.haumacher.imageServer.shared.model.KeptPhoto photo : _originals.rescue(plan, null)) {
						String entry = entryOf(photo.getPhoto());
						kept.computeIfAbsent(entry, x -> new ArrayList<>()).add(photo);
						keptTitles.putIfAbsent(entry, photo.getTitle());
					}
				} catch (IOException ex) {
					// Nothing that is still referenced goes into the trash: the names it belongs to are
					// not deleted, and what moved before the failure is where its album says.
					LOG.log(Level.WARNING, "Cannot keep the referenced photos of '" + dir + "': " + ex.getMessage(), ex);
					for (ReferencedOriginals.Receiver receiver : plan.receivers()) {
						Integer slot = slots.get(entryOf(receiver.doomed().label()));
						if (slot != null && outcomes[slot.intValue()] == null) {
							outcomes[slot.intValue()] = outcome(names.get(slot.intValue()), "", failed(ex.getMessage()));
						}
					}
				}
			}
			for (int n = 0, size = names.size(); n < size; n++) {
				String name = names.get(n);
				if (outcomes[n] != null || !Integer.valueOf(n).equals(slots.get(name))) {
					continue;
				}
				List<de.haumacher.imageServer.shared.model.KeptPhoto> photos = kept.get(name);

				File entry = new File(dir, name);
				if (photos != null && !entry.isDirectory()) {
					// Moved into the album that references it, see issue #307.
					outcomes[n] = outcome(name, photos.get(0).getName(), ReferencedOriginals.kept(keptTitles.get(name)))
						.setKept(photos);
					continue;
				}
				if (!entry.isDirectory()) {
					// A single image: it is moved into the album this one has in the trash, by the
					// move of issue #47, all of them in one go below.
					images.add(name);
					continue;
				}
				try {
					outcomes[n] = delete(entry);
					if (photos != null) {
						outcomes[n].setKept(photos);
					}
					changed = true;
				} catch (IOException ex) {
					LOG.log(Level.WARNING, "Cannot delete '" + entry.getAbsolutePath() + "': " + ex.getMessage(), ex);
					outcomes[n] = outcome(name, "", failed(ex.getMessage()));
				}
			}

			if (!images.isEmpty()) {
				changed = true;
				fill(outcomes, names, deleteImages(folder, images));
			}
		} finally {
			if (changed) {
				// The folder and everything that was below it: the listing shows one entry less,
				// and whatever a preview cache held for a path that is gone is derived data.
				_cache.invalidateTree(folder);
			}
		}

		MoveResult result = MoveResult.create();
		for (int n = 0, size = names.size(); n < size; n++) {
			// A name that reached neither branch cannot happen; saying so beats an empty slot.
			result.addOutcome(outcomes[n] == null ? outcome(names.get(n), "", failed("not handled")) : outcomes[n]);
		}
		return result;
	}

	/**
	 * Deletes every photograph of the given album that is rated {@link Ratings#TRASH} from disk, see
	 * issue #152.
	 *
	 * <p>
	 * The purge of an album's trash, and the one act of this server that removes a photograph for
	 * good. Per photograph: the original is unlinked, its
	 * {@link de.haumacher.imageServer.shared.model.ImagePart} leaves the album's sidecar, its entry
	 * leaves the {@value HashCache#FILE_NAME}, and the files the server generated from it in the
	 * album's {@value PreviewCache#CACHE_DIRECTORY_NAME} — its preview, its playback rendition and
	 * teaser, its face crops, each under its <code>.tmp</code> name too — are deleted with it (see
	 * {@link #generatedOf(File, String)}). Nothing else is touched: no other photograph, no foreign
	 * file, no other cache file; the <code>faces.json</code> entry, keyed by the content hash, may
	 * stay, because it describes contents and not a file.
	 * </p>
	 *
	 * <p>
	 * The photographs go <em>one by one</em>, a group's members as much as a plain part: the
	 * rating belongs to one photograph, and a trashed representative must not take the members
	 * somebody kept with it. A group loses what was trashed of it, and a group left with one member
	 * becomes that plain part.
	 * </p>
	 *
	 * <p>
	 * Like {@link #removable(File)}, the whole list of files is computed before anything is
	 * touched: a photograph the sidecar names that is not a plain regular file of this very folder
	 * — gone, a directory, a link, a name that is a path — refuses the whole request, and nothing
	 * is deleted at all.
	 * </p>
	 *
	 * @param folder
	 *        The album to purge.
	 * @return One outcome per photograph, {@link #PURGED} with no new name; empty where the album
	 *         holds nothing rated {@link Ratings#TRASH} (or is no album at all).
	 * @throws MoveRefused
	 *         If the folder does not exist, or one of the photographs cannot be resolved to a file of
	 *         it.
	 */
	public MoveResult purge(PathInfo folder) throws MoveRefused, IOException {
		return purge(folder, false);
	}

	/**
	 * {@link #purge(PathInfo)}, or what it would do, see issue #307.
	 *
	 * <p>
	 * A photograph rated as trash that another album still references is never deleted from disk:
	 * no reference ever points into the trash, and one that does was left by a build before issue
	 * #307 (or written behind the server's back). The purge heals it before any file is destroyed:
	 * the photograph moves into the album of its oldest reference, in that reference's place, and
	 * is unrated there &mdash; the trash rating was a delete in the album it left, and a delete of a
	 * referenced photograph is exactly this move, see {@link ReferencedOriginals}. Its outcome says
	 * so and names the album
	 * ({@link MoveOutcome#getKept()}). A dry run changes nothing and answers one outcome per
	 * photograph that would be purged or kept, the kept ones naming their album.
	 * </p>
	 *
	 * @param dryRun
	 *        Whether to answer what would happen and do nothing.
	 */
	public MoveResult purge(PathInfo folder, boolean dryRun) throws MoveRefused, IOException {
		File dir = folder.toFile();
		if (!dir.isDirectory()) {
			throw new MoveRefused(HttpServletResponse.SC_NOT_FOUND, FOLDER_MISSING);
		}
		MoveResult result = MoveResult.create();
		Resource resource = _cache.lookup(folder);
		if (!(resource instanceof AlbumInfo)) {
			return result;
		}
		AlbumInfo album = (AlbumInfo) resource;
		List<ImagePart> trashed = trashed(album);
		if (trashed.isEmpty()) {
			return result;
		}

		// Everything that will be deleted, before anything is: one name that does not resolve and
		// nothing happens.
		Path dirPath = dir.getAbsoluteFile().toPath().normalize();
		List<File> originals = new ArrayList<>();
		Map<Integer, File> companions = new HashMap<>();
		List<List<File>> generated = new ArrayList<>();
		for (ImagePart image : trashed) {
			String name = image.getName();
			File file = new File(dir, name);
			Path path = file.getAbsoluteFile().toPath().normalize();
			if (!isPlainName(name) || !dirPath.equals(path.getParent())
				|| !Files.isRegularFile(path, LinkOption.NOFOLLOW_LINKS)) {
				throw new MoveRefused(HttpServletResponse.SC_CONFLICT, purgeUnresolved(name));
			}
			originals.add(file);
			List<File> derived = generatedOf(dir, name);
			// A raw and its JPEG are one photograph, and a purge deletes both, see issue #191. The
			// loader answers a companion only where it is a regular raw file of this folder.
			String raw = image.getRaw();
			if (raw != null && !raw.isEmpty()) {
				File companion = RawPairs.companion(dir, image);
				if (companion == null || !dirPath.equals(companion.getAbsoluteFile().toPath().normalize().getParent())) {
					throw new MoveRefused(HttpServletResponse.SC_CONFLICT, purgeUnresolved(raw));
				}
				companions.put(Integer.valueOf(originals.size() - 1), companion);
				derived.addAll(generatedOf(dir, raw));
			}
			generated.add(derived);
		}

		// What other albums still show is kept there, see issue #307: after everything was checked,
		// before anything is deleted.
		if (_originals != null) {
			List<ReferencedOriginals.Doomed> doomed = new ArrayList<>();
			for (ImagePart image : trashed) {
				ReferencedOriginals.Doomed photo = ReferencedOriginals.photo(folder, image.getName(), image.getName());
				if (photo != null) {
					doomed.add(photo);
				}
			}
			ReferencedOriginals.Plan plan = _originals.plan(doomed, new ArrayList<>());
			if (dryRun) {
				Map<String, ReferencedOriginals.Receiver> byName = new HashMap<>();
				for (ReferencedOriginals.Receiver receiver : plan.receivers()) {
					byName.put(receiver.doomed().label(), receiver);
				}
				for (ImagePart image : trashed) {
					MoveOutcome planned = outcome(image.getName(), "", "");
					ReferencedOriginals.Receiver receiver = byName.get(image.getName());
					if (receiver != null) {
						planned.addKept(receiver.expected());
					}
					result.addOutcome(planned);
				}
				return result;
			}
			if (!plan.isEmpty()) {
				// Unrated where it arrives: it was shown there, and stays shown.
				Map<PathInfo, Integer> unrated = new HashMap<>();
				for (ReferencedOriginals.Receiver receiver : plan.receivers()) {
					unrated.put(receiver.doomed().photo(), Integer.valueOf(0));
				}
				try {
					for (de.haumacher.imageServer.shared.model.KeptPhoto photo : _originals.rescue(plan, unrated)) {
						result.addOutcome(outcome(photo.getPhoto(), photo.getName(), ReferencedOriginals.keptInTrash(photo.getTitle()))
							.addKept(photo));
					}
				} finally {
					_cache.invalidateTree(folder);
				}
				// The rest as it stands now: nothing of it is referenced any more.
				DeleteService rest = new DeleteService(_spaceRoot, _cache).remembering(_deleted);
				for (MoveOutcome outcome : rest.purge(folder, false).getOutcomes()) {
					result.addOutcome(outcome);
				}
				return result;
			}
		} else if (dryRun) {
			for (ImagePart image : trashed) {
				result.addOutcome(outcome(image.getName(), "", ""));
			}
			return result;
		}

		// Read before the files go, so that the refresh below sees them vanish.
		HashCache hashes = new HashCache(dir);
		if (_deleted != null) {
			// Before the files go: a file that stays after all is present, whatever is remembered.
			Map<String, String> hashByName = hashes.storedHashByName();
			List<String> gone = new ArrayList<>();
			for (int n = 0, size = originals.size(); n < size; n++) {
				gone.add(hashByName.get(originals.get(n).getName()));
				File companion = companions.get(Integer.valueOf(n));
				gone.add(companion == null ? null : hashByName.get(companion.getName()));
			}
			gone.removeIf(hash -> hash == null);
			_deleted.add(gone);
		}
		boolean changed = false;
		try {
			for (int n = 0, size = trashed.size(); n < size; n++) {
				ImagePart image = trashed.get(n);
				File original = originals.get(n);
				try {
					Files.delete(original.toPath());
				} catch (IOException ex) {
					LOG.log(Level.WARNING, "Cannot delete '" + original.getAbsolutePath() + "': " + ex.getMessage(), ex);
					result.addOutcome(outcome(image.getName(), "", failed(ex.getMessage())));
					continue;
				}
				MoveService.detach(album, image);
				changed = true;
				File companion = companions.get(Integer.valueOf(n));
				if (companion != null) {
					try {
						Files.delete(companion.toPath());
						LOG.info("Purged '" + companion.getAbsolutePath() + "', the raw of '" + original.getName() + "'.");
					} catch (IOException ex) {
						// The photograph is gone; its raw is left as a photograph of its own, which is
						// what the next read shows and the next purge of it deletes.
						LOG.log(Level.WARNING, "Cannot delete '" + companion.getAbsolutePath() + "': " + ex.getMessage(), ex);
					}
				}
				for (File file : generated.get(n)) {
					if (!file.delete() && file.exists()) {
						// Derived data: what cannot be deleted is abandoned, the photograph is gone.
						LOG.warning("Cannot delete the cached file '" + file.getAbsolutePath() + "'.");
					}
				}
				LOG.info("Purged '" + original.getAbsolutePath() + "': it was rated as trash.");
				result.addOutcome(outcome(image.getName(), "", PURGED));
			}
		} finally {
			if (changed) {
				try {
					MoveService.repairIndexPicture(album);
					UpdateTransient.updateTransient(album);
					ImageServlet.storeSidecar(dir, MoveService.json(album));
					// The hashes of the vanished files go with them: a refresh forgets what is gone.
					hashes.refresh();
					hashes.flush();
				} finally {
					_cache.invalidateTree(folder);
				}
			}
		}
		return result;
	}

	/**
	 * The photographs of the given album rated {@link Ratings#TRASH}, group members counted one by
	 * one, in the order the album holds them.
	 */
	static List<ImagePart> trashed(AlbumInfo album) {
		List<ImagePart> result = new ArrayList<>();
		for (AlbumPart part : album.getParts()) {
			if (part instanceof ImagePart) {
				addTrashed(result, (ImagePart) part);
			} else if (part instanceof ImageGroup) {
				for (ImagePart member : ((ImageGroup) part).getImages()) {
					addTrashed(result, member);
				}
			}
		}
		return result;
	}

	private static void addTrashed(List<ImagePart> result, ImagePart image) {
		// A reference is no file of the album to purge, see issue #307.
		if (image.getRating() <= Ratings.TRASH && !PhotoCollections.isReference(image)) {
			result.add(image);
		}
	}

	/**
	 * The files of the given folder's {@value PreviewCache#CACHE_DIRECTORY_NAME} the server generated
	 * from the photograph of the given name, see {@link #purge(PathInfo)}.
	 *
	 * <p>
	 * A name rule, exact per kind, and {@link CacheRefresh#isGenerated(String)} has to name the file
	 * too: the preview (named as {@link PreviewCache#createPreview(File)} names it), the display
	 * rendition of a HEIC ({@link PreviewCache#displayFile(File)}, issue #186), the two video
	 * renditions ({@link VideoRenditions.Kind#fileName(String)}) and the face crops of either naming
	 * (<code>face-&lt;name&gt;-f&lt;12 hex&gt;.jpg</code>, <code>face-&lt;name&gt;-&lt;n&gt;.jpg</code>), the
	 * previews of its crops (<code>preview-&lt;name&gt;-c&lt;12 hex&gt;.&lt;type&gt;</code>, issue #212),
	 * its large previews (<code>preview-&lt;name&gt;-large.&lt;type&gt;</code> and
	 * <code>preview-&lt;name&gt;-large-c&lt;12 hex&gt;.&lt;type&gt;</code>, issue #241),
	 * each also under its {@value PreviewCache#TMP_SUFFIX} name and with the
	 * {@value PreviewCache#SOURCE_SUFFIX} record a build of issue #235 may have left beside it (none
	 * is written since issue #256). A file of another photograph whose
	 * name merely begins with this one's is never matched.
	 * </p>
	 */
	static List<File> generatedOf(File dir, String name) {
		List<File> result = new ArrayList<>();
		File[] files = CacheRefresh.cacheDir(dir).listFiles();
		if (files == null) {
			return result;
		}
		String suffix = Util.suffix(name);
		String previewType = "png".equals(suffix) ? "png" : "jpg";
		Set<String> exact = new HashSet<>();
		exact.add(PreviewCache.PREVIEW_PREFIX + name + (previewType.equals(suffix) ? "" : "." + previewType));
		for (VideoRenditions.Kind kind : VideoRenditions.Kind.values()) {
			exact.add(kind.fileName(name));
		}
		exact.add(PreviewCache.DISPLAY_PREFIX + name + "." + PreviewCache.DISPLAY_EXTENSION);
		// The large preview of a starred tile, see issue #241.
		exact.add(PreviewCache.PREVIEW_PREFIX + name + PreviewCache.LARGE_INFIX + "." + previewType);
		String cropPrefix = de.haumacher.imageServer.faces.FaceIndex.CROP_PREFIX + name + "-";
		// The previews of a cropped photograph, one per region it was ever cut to, see issue #212.
		String cutPrefix = PreviewCache.PREVIEW_PREFIX + name + PreviewCache.CROP_INFIX;
		String largeCutPrefix = PreviewCache.PREVIEW_PREFIX + name + PreviewCache.LARGE_INFIX + PreviewCache.CROP_INFIX;
		// The posters of a video, one per moment it was ever shown at, see issue #285.
		String posterPrefix = PreviewCache.PREVIEW_PREFIX + name + PreviewCache.POSTER_INFIX;
		for (File file : files) {
			String fileName = file.getName();
			if (!file.isFile() || Files.isSymbolicLink(file.toPath()) || !CacheRefresh.isGenerated(fileName)) {
				continue;
			}
			// The temporary name and a leftover record of the original count as the file, see issue #256.
			String plain = CacheRefresh.plain(fileName);
			if (exact.contains(plain)
				|| (plain.startsWith(cropPrefix) && CROP_KEY.matcher(plain.substring(cropPrefix.length())).matches())
				|| (plain.startsWith(cutPrefix) && CUT_KEY.matcher(plain.substring(cutPrefix.length())).matches())
				|| (plain.startsWith(largeCutPrefix)
					&& CUT_KEY.matcher(plain.substring(largeCutPrefix.length())).matches())
				|| (plain.startsWith(posterPrefix)
					&& POSTER_KEY.matcher(plain.substring(posterPrefix.length())).matches())) {
				result.add(file);
			}
		}
		return result;
	}

	/** What follows <code>preview-&lt;name&gt;-c</code> in the name of a cut preview, see issue #212. */
	private static final Pattern CUT_KEY = Pattern.compile("[0-9a-f]{12}\\.(jpg|png)");

	/** What follows <code>preview-&lt;name&gt;-p</code> in the name of a video's poster, see issue #285. */
	private static final Pattern POSTER_KEY = Pattern.compile("[1-9][0-9]*\\.jpg");

	/** What follows <code>face-&lt;name&gt;-</code> in the name of a crop, see issues #124 and #141. */
	private static final Pattern CROP_KEY = Pattern.compile("(f[0-9a-fA-F]{12}|[0-9]+)\\.[jJ][pP][gG]");

	/**
	 * Moves the named images of the given album into the album it has in the trash, see issue
	 * #131.
	 *
	 * <p>
	 * Deleting a single photograph is the move of issue #47 and nothing else: the file is renamed,
	 * its {@link de.haumacher.imageServer.shared.model.ImagePart} leaves the album's sidecar and
	 * lands in the one of the trash album, and its hash entry (with the contributor it names, see
	 * issue #53) rides along. Nothing is unlinked, here as everywhere: what left the album is in
	 * <code>{@value UserStore#DIRECTORY_NAME}/{@value #TRASH_FOLDER}/&lt;album&gt;/</code>, where
	 * its owner can find it — and find it together with the other photographs of the album it came
	 * from, which is why the trash holds an album per album and not one heap.
	 * </p>
	 *
	 * <p>
	 * The trash album is a folder like any other: the move writes its sidecar (the generic album a
	 * folder without one is described by) and its hash cache, so that it reads as an album from
	 * disk. A name it already holds is given a free one exactly as a colliding upload is, and
	 * contents it already holds make the file a duplicate, which is set aside rather than
	 * overwritten.
	 * </p>
	 */
	private MoveResult deleteImages(PathInfo folder, List<String> names) throws IOException {
		// The album keeps its name in the trash, so that what was thrown away is findable by where
		// it came from. At the root of a space that is the name of the space folder itself.
		String albumName = folder.getName();
		File trashAlbum = new File(trashFolder(_spaceRoot), albumName);
		if (!trashAlbum.isDirectory() && !trashAlbum.mkdirs()) {
			throw new IOException("Cannot create the trash folder: " + trashAlbum.getAbsolutePath());
		}
		PathInfo target = new PathInfo(_spaceRoot,
			Paths.get(UserStore.DIRECTORY_NAME, TRASH_FOLDER, albumName));
		try {
			MoveResult moved = new MoveService(_cache).move(folder, target, names);
			if (_deleted != null) {
				_deleted.addBelow(trashAlbum);
			}
			return moved;
		} catch (MoveRefused ex) {
			// The target is the server's own folder and the source has just been checked; a
			// refusal here concerns the request as a whole and every named image alike.
			MoveResult result = MoveResult.create();
			for (String name : names) {
				result.addOutcome(outcome(name, "", failed(ex.getMessage())));
			}
			return result;
		}
	}

	/** The name of the request a kept photograph's label belongs to: its first segment. */
	private static String entryOf(String label) {
		int slash = label.indexOf('/');
		return slash < 0 ? label : label.substring(0, slash);
	}

	/** Puts the outcomes of the image move back into the slots of the names that asked for them. */
	private static void fill(MoveOutcome[] outcomes, List<String> names, MoveResult moved) {
		for (MoveOutcome moveOutcome : moved.getOutcomes()) {
			for (int n = 0, size = names.size(); n < size; n++) {
				if (outcomes[n] == null && names.get(n).equals(moveOutcome.getName())) {
					String message = moveOutcome.getMessage();
					outcomes[n] = outcome(moveOutcome.getName(), moveOutcome.getNewName(),
						message.isEmpty() ? trashed(moveOutcome.getNewName()) : message);
					break;
				}
			}
		}
	}

	/** Why the named entry cannot be deleted, <code>null</code> while it can. */
	private String refuse(File dir, String name) {
		if (!isPlainName(name)) {
			// A name starting with a dot is the server's own business and no album entry; a name
			// that is a path is no name at all.
			return notAnEntry(name);
		}
		File entry = new File(dir, name);
		if (!entry.exists()) {
			return notFound(name);
		}
		if (!entry.isDirectory()) {
			if (!ResourceCache.isImage(entry)) {
				// A sidecar, a note, whatever else lies beside the photographs: this endpoint
				// deletes albums, folders and photographs, and says so rather than doing
				// something else.
				return notAnEntry(name);
			}
			return null;
		}
		Path path = entry.getAbsoluteFile().toPath().normalize();
		if (path.equals(_spaceRoot.toAbsolutePath().normalize())) {
			// Not reachable through a plain name today; the rule is stated where it is decided.
			return ROOT_REFUSED;
		}
		return null;
	}

	/** Removes the given folder, or renames it into the trash of its space. */
	private MoveOutcome delete(File entry) throws IOException {
		String name = entry.getName();
		List<File> removable = removable(entry);
		if (removable != null) {
			remove(removable);
			LOG.info("Removed '" + entry.getAbsolutePath() + "': it held no image.");
			return outcome(name, "", REMOVED);
		}

		File target = trashName(name);
		Files.move(entry.toPath(), target.toPath());
		if (_deleted != null) {
			_deleted.addBelow(target);
		}
		LOG.info("Moved '" + entry.getAbsolutePath() + "' to the trash as '" + target.getAbsolutePath() + "'.");
		return outcome(name, target.getName(), trashed(target.getName()));
	}

	/**
	 * Everything below the given folder that may be physically deleted, the folder itself last.
	 *
	 * <p>
	 * <code>null</code> as soon as one file is found that the server did not write — a photograph
	 * above all, but a text file of the owner's just as much. This is the whole of the doctrine:
	 * the answer is computed before anything is touched, so a folder is either removed completely
	 * or not at all, and a single original anywhere below sends the whole folder to the trash
	 * instead.
	 * </p>
	 *
	 * <p>
	 * What counts as the server's own:
	 * </p>
	 * <ul>
	 * <li>The sidecars of a folder: <code>index.json</code>, the timestamped backups a sidecar
	 * write leaves behind (see {@link ImageServlet#storeSidecar(File, byte[])}) and the hash cache
	 * {@value HashCache#FILE_NAME}.</li>
	 * <li>Everything inside a {@value PreviewCache#CACHE_DIRECTORY_NAME} directory. That directory
	 * belongs to the server, and a folder left behind because one stray file sits in it would be
	 * neither deleted nor findable.</li>
	 * </ul>
	 *
	 * <p>
	 * And the one thing besides that the server did not write but deletes all the same: what other
	 * systems {@link LibraryFiles#GENERATED generate}, a file of such a name or a folder of such a
	 * name with everything in it, wherever it lies below (issue #173, the author's decision). A
	 * folder is never saved by what a NAS wrote into it. A folder in which a NAS
	 * {@link LibraryFiles#HELD holds the user's own files} (its recycle bin, a snapshot) is the
	 * opposite: like a foreign file it sends the folder to the trash, contents untouched, even when
	 * it is empty.
	 * </p>
	 *
	 * <p>
	 * A file in the cache directory is still <em>looked at</em>: an image there that
	 * {@link CacheRefresh#isGenerated(String) the server did not generate} counts as a picture like
	 * any other and sends the folder to the trash, files and all. Nothing anybody may want back is
	 * ever deleted for the sake of a directory name.
	 * </p>
	 */
	static List<File> removable(File folder) {
		List<File> result = new ArrayList<>();
		return collect(folder, false, result) ? result : null;
	}

	/**
	 * Collects what may be deleted below the given directory, depth first.
	 *
	 * @param inCache
	 *        Whether this directory lies inside a {@value PreviewCache#CACHE_DIRECTORY_NAME}
	 *        directory.
	 * @return Whether everything found may be deleted.
	 */
	private static boolean collect(File dir, boolean inCache, List<File> result) {
		File[] contents = dir.listFiles();
		if (contents == null) {
			// A directory that cannot be listed is not one whose contents anybody may delete.
			return false;
		}
		for (File file : contents) {
			if (Files.isSymbolicLink(file.toPath())) {
				// A link points somewhere this folder does not own. Deleting it would delete a
				// name, and walking it would delete somebody else's files; the folder goes to the
				// trash instead, where the link travels along as the name it is.
				return false;
			}
			if (LibraryFiles.isHeld(file.getName())) {
				// A NAS's recycle bin or snapshot holds the user's own files: never unlinked, the
				// folder goes to the trash with it, see issue #173.
				return false;
			}
			if (LibraryFiles.isGenerated(file.getName())) {
				// What another system writes into every folder it sees (Synology's @eaDir with its
				// own thumbnails, Thumbs.db, .DS_Store): generated like the server's own files, never
				// a picture of anybody's, and gone with the folder it was written into, see issue
				// #173.
				if (!collectLitter(file, result)) {
					return false;
				}
			} else if (file.isDirectory()) {
				if (!collect(file, inCache || PreviewCache.CACHE_DIRECTORY_NAME.equals(file.getName()), result)) {
					return false;
				}
			} else if (isPicture(file, inCache) || !deletable(file, inCache)) {
				return false;
			} else {
				result.add(file);
			}
		}
		// After its contents: a directory is removed when it is empty and never before.
		result.add(dir);
		return true;
	}

	/**
	 * Collects a {@link LibraryFiles#isGenerated(String) generated} file, or a generated folder
	 * with everything below it, depth first.
	 *
	 * <p>
	 * Nothing inside is looked at as a picture: Synology's <code>@eaDir</code> is full of JPEGs,
	 * and every one of them is DSM's thumbnail of a photograph that lies (or lay) beside it. A link
	 * still refuses, for the reason {@link #collect(File, boolean, List)} gives.
	 * </p>
	 *
	 * @return Whether everything found may be deleted.
	 */
	private static boolean collectLitter(File litter, List<File> result) {
		if (litter.isDirectory()) {
			File[] contents = litter.listFiles();
			if (contents == null) {
				return false;
			}
			for (File file : contents) {
				if (Files.isSymbolicLink(file.toPath()) || !collectLitter(file, result)) {
					return false;
				}
			}
		}
		result.add(litter);
		return true;
	}

	/**
	 * Whether the given file is a picture that must never be deleted.
	 *
	 * <p>
	 * A preview, a playback rendition and a teaser are pictures of a picture; everything else that
	 * {@link ResourceCache#isImage(File) looks like an image} is one, wherever it lies.
	 * </p>
	 */
	private static boolean isPicture(File file, boolean inCache) {
		if (inCache && CacheRefresh.isGenerated(file.getName())) {
			return false;
		}
		return ResourceCache.isImage(file);
	}

	/** Whether the given file is one the server itself wrote, see {@link #removable(File)}. */
	private static boolean deletable(File file, boolean inCache) {
		if (inCache) {
			return true;
		}
		String name = file.getName();
		return "index.json".equals(name) || name.startsWith("index.json.") || HashCache.FILE_NAME.equals(name);
	}

	/** Deletes the collected files, in the order they were collected. */
	private static void remove(List<File> files) throws IOException {
		for (File file : files) {
			if (!file.delete() && file.exists()) {
				throw new IOException("Cannot delete '" + file.getAbsolutePath() + "'.");
			}
		}
	}

	/**
	 * Where a folder of the given name lands in the trash of its space.
	 *
	 * <p>
	 * Its own name while the trash is free of it, and
	 * <code>&lt;yyyyMMdd-HHmmss&gt;-&lt;name&gt;</code> otherwise: the prefix says when the album
	 * was thrown away, sorts by that, and reads as what it is. Two deletions within one second get
	 * a number behind the whole name, the way a colliding upload does (see
	 * {@link ImageServlet#freeName(File, String)}, which cannot be used here: it numbers before
	 * the file extension, and a folder has none).
	 * </p>
	 */
	private File trashName(String name) throws IOException {
		File trash = trashFolder(_spaceRoot);
		if (!trash.isDirectory() && !trash.mkdirs()) {
			throw new IOException("Cannot create the trash folder: " + trash.getAbsolutePath());
		}
		File plain = new File(trash, name);
		if (!plain.exists()) {
			return plain;
		}
		String stamped = ZonedDateTime.now(ZoneId.systemDefault()).format(STAMP) + "-" + name;
		File result = new File(trash, stamped);
		for (int num = 2; result.exists(); num++) {
			result = new File(trash, stamped + "-" + num);
		}
		return result;
	}

	/**
	 * Whether every one of the given names is a photograph of the given folder, see issue #131.
	 *
	 * <p>
	 * What decides whether the contributor exception of issue #53 can apply at all: it lets
	 * somebody take their own photograph back out of an album, and never a whole album out of a
	 * listing. One name that is not an image of this folder — a folder, or nothing at all — and
	 * the request is an edit of the folder, refused as such.
	 * </p>
	 */
	public static boolean onlyImages(File dir, List<String> names) {
		if (names.isEmpty()) {
			return false;
		}
		for (String name : names) {
			if (!isPlainName(name)) {
				return false;
			}
			File entry = new File(dir, name);
			if (!entry.isFile() || !ResourceCache.isImage(entry)) {
				return false;
			}
		}
		return true;
	}

	/** Whether the given name addresses a single entry of a folder, see {@link MoveService}. */
	private static boolean isPlainName(String name) {
		if (name == null || name.isEmpty() || LibraryFiles.isIgnored(name)) {
			return false;
		}
		return name.indexOf('/') < 0 && name.indexOf('\\') < 0 && !name.equals("..");
	}

	private static MoveOutcome outcome(String name, String newName, String message) {
		return MoveOutcome.create().setName(name).setNewName(newName).setMessage(message);
	}

	/**
	 * The one line a start-up says about a duplicates folder left below the base folder of a
	 * multi-space server, see issue #109.
	 *
	 * <p>
	 * Until this change {@link MoveService} set a duplicate aside below the folder the server was
	 * started with; since it sets it aside below the caller's <em>space</em>, a server hosting
	 * several spaces has a folder nobody writes to any more. Nothing is moved and nothing is
	 * deleted — those are somebody's photographs — but a folder nothing will ever mention again is
	 * mentioned once, so that it is not simply forgotten.
	 * </p>
	 *
	 * @param basePath
	 *        The folder the server was started with.
	 * @return The line to print, <code>null</code> where there is no such folder.
	 */
	public static String legacyDuplicates(Path basePath) {
		File folder = basePath.resolve(UserStore.DIRECTORY_NAME).resolve(MoveService.DUPLICATES_FOLDER).toFile();
		String[] contents = folder.list();
		if (contents == null) {
			return null;
		}
		return "Set-aside duplicates of an earlier version are in '" + folder.getAbsolutePath() + "' ("
			+ contents.length + " file(s)); they stay there — new ones are set aside below each space's "
			+ UserStore.DIRECTORY_NAME + "/" + MoveService.DUPLICATES_FOLDER + ".";
	}

}
