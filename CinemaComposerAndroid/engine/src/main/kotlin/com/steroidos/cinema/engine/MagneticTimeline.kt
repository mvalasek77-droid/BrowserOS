package com.steroidos.cinema.engine

/** Roles are the organising axis in a magnetic timeline — not tracks. */
enum class RoleKind { VIDEO, AUDIO, TITLE }

data class Role(val name: String, val subrole: String? = null, val kind: RoleKind) {
    val fcpxmlValue: String get() = if (subrole.isNullOrEmpty()) name else "$name.$subrole"

    companion object {
        val VIDEO = Role("Video", kind = RoleKind.VIDEO)
        val TITLES = Role("Titles", kind = RoleKind.TITLE)
        val DIALOGUE = Role("Dialogue", kind = RoleKind.AUDIO)
        val MUSIC = Role("Music", kind = RoleKind.AUDIO)
        val EFFECTS = Role("Effects", kind = RoleKind.AUDIO)
        val STANDARD = listOf(VIDEO, TITLES, DIALOGUE, MUSIC, EFFECTS)
    }
}

/**
 * What a clip points at. Generated media has no file until the conductor has
 * run, so [url] stays null and [sourceDuration] stays zero, which this engine
 * reads as "unbounded" so roll and slide have room before anything exists.
 */
data class MediaRef(
    val assetId: String,
    val name: String,
    val url: String? = null,
    val sourceDuration: RationalTime = RationalTime.ZERO,
    val hasVideo: Boolean = true,
    val hasAudio: Boolean = false,
)

sealed class ItemContent {
    data class Media(val ref: MediaRef) : ItemContent()
    data object Gap : ItemContent()
    data class Title(val text: String) : ItemContent()

    val mediaRef: MediaRef? get() = (this as? Media)?.ref
    val isGap: Boolean get() = this is Gap
}

/** One generation of one shot, with what it cost and where its footage is. */
data class Take(
    val id: String,
    val toolId: String,
    val cost: Double,
    val prompt: String? = null,
    val quality: Double? = null,
    val mediaUrl: String? = null,
) {
    val isRendered: Boolean get() = !mediaUrl.isNullOrEmpty()
}

/** Final Cut's audition: alternatives on one clip with a single pick. */
data class Audition(val alternatives: List<Take> = emptyList(), val selectedId: String? = null) {
    val selected: Take?
        get() = alternatives.firstOrNull { it.id == selectedId } ?: alternatives.firstOrNull()

    /** What was spent on readings nobody will see. */
    val costOfDiscarded: Double
        get() = alternatives.filter { it.id != selected?.id }.sumOf { it.cost }
}

data class Provenance(
    val takeId: String? = null,
    val toolId: String? = null,
    val cost: Double = 0.0,
    val prompt: String? = null,
)

/**
 * One item in a sequence.
 *
 * In the primary storyline an item's start is implicit — it begins where the
 * previous one ends, which is what makes the timeline magnetic. A *connected*
 * item instead carries a [lane] (positive above the storyline, negative below)
 * and an [offset] measured from its anchor's start, so it travels with the shot
 * it belongs to rather than sitting at a fixed time.
 */
data class TimelineItem(
    val id: String,
    val name: String,
    val content: ItemContent,
    val duration: RationalTime,
    val sourceIn: RationalTime = RationalTime.ZERO,
    val lane: Int = 0,
    val offset: RationalTime = RationalTime.ZERO,
    val role: Role = Role.VIDEO,
    val isEnabled: Boolean = true,
    val isLocked: Boolean = false,
    val audition: Audition? = null,
    val provenance: Provenance = Provenance(),
    val connected: List<TimelineItem> = emptyList(),
) {
    val sourceOut: RationalTime get() = sourceIn + duration
    val hasAudio: Boolean get() = role.kind == RoleKind.AUDIO || (content.mediaRef?.hasAudio ?: false)
    val cost: Double get() = audition?.selected?.cost ?: provenance.cost
    val costOfDiscardedTakes: Double get() = audition?.costOfDiscarded ?: 0.0

    /** Generated media that has not been rendered yet points at no file. */
    val isMissingMedia: Boolean
        get() = content.mediaRef?.let { it.url.isNullOrEmpty() } ?: false

    companion object {
        private var counter = 0L
        fun nextId(): String = "item-${++counter}-${(0..0xFFFF).random().toString(16)}"

        fun gap(duration: RationalTime): TimelineItem =
            TimelineItem(nextId(), "Gap", ItemContent.Gap, duration)
    }
}

data class TimelineFormat(
    val rate: FrameRate = FrameRate.FPS_24,
    val width: Int = 1920,
    val height: Int = 1080,
    val colorSpace: String = "Rec. 709",
)

/** An item resolved to absolute time — what the timeline view draws. */
data class PlacedItem(
    val item: TimelineItem,
    val start: RationalTime,
    val lane: Int,
    val anchorId: String? = null,
) {
    val end: RationalTime get() = start + item.duration
    val isConnected: Boolean get() = anchorId != null
}

/**
 * Why an edit was refused — a locked clip, a blade outside the clip, a trim
 * with no handle left. All of these are routine in an editor, so the UI reports
 * them rather than treating them as faults.
 */
class EditException(message: String) : Exception(message)

/**
 * The magnetic timeline.
 *
 * Final Cut's model, not Avid's: a primary storyline that cannot contain
 * overlaps or accidental gaps, and connected clips that hang off it by lane.
 * Deleting from the storyline closes the hole; everything attached moves with
 * the shot it was attached to. Tracks — and the whole class of bugs where audio
 * slips out of sync with its picture — simply do not exist here.
 *
 * Immutable: every edit returns a new timeline. The Swift original used mutating
 * structs; this is the same semantics in the shape Kotlin and Compose expect,
 * which also makes undo a matter of keeping the previous value.
 */
data class MagneticTimeline(
    val name: String = "Sequence 1",
    val format: TimelineFormat = TimelineFormat(),
    val spine: List<TimelineItem> = emptyList(),
    val roles: List<Role> = Role.STANDARD,
) {
    val rate: FrameRate get() = format.rate

    // ── reading ────────────────────────────────────────────────────────────

    val duration: RationalTime
        get() = spine.fold(RationalTime.ZERO) { acc, item -> acc + item.duration }

    val contentEnd: RationalTime
        get() = placedItems.fold(RationalTime.ZERO) { acc, p -> RationalTime.max(acc, p.end) }

    val costOfCut: Double get() = placedItems.sumOf { it.item.cost }
    val costOfUnusedTakes: Double get() = placedItems.sumOf { it.item.costOfDiscardedTakes }

    /** Where a storyline item begins. Implicit position is the whole point. */
    fun spineStart(index: Int): RationalTime {
        if (index <= 0 || index > spine.size) return RationalTime.ZERO
        return spine.take(index).fold(RationalTime.ZERO) { acc, i -> acc + i.duration }
    }

    fun spineIndex(itemId: String): Int? = spine.indexOfFirst { it.id == itemId }.takeIf { it >= 0 }

    /** Every item resolved to absolute time, storyline and connected alike. */
    val placedItems: List<PlacedItem>
        get() {
            val out = mutableListOf<PlacedItem>()
            var cursor = RationalTime.ZERO
            for (item in spine) {
                out += PlacedItem(item, cursor, 0, null)
                appendConnected(item, cursor, out)
                cursor += item.duration
            }
            return out
        }

    private fun appendConnected(anchor: TimelineItem, anchorStart: RationalTime,
                                into: MutableList<PlacedItem>) {
        for (child in anchor.connected) {
            val start = anchorStart + child.offset
            into += PlacedItem(child, start, child.lane, anchor.id)
            appendConnected(child, start, into)
        }
    }

    fun placed(itemId: String): PlacedItem? = placedItems.firstOrNull { it.item.id == itemId }
    fun item(itemId: String): TimelineItem? = placed(itemId)?.item

    /** Lanes top to bottom, the way the timeline draws them. */
    val laneOrder: List<Int> get() = (placedItems.map { it.lane } + 0).distinct().sortedDescending()

    /** The storyline item under a point in time. */
    fun storylineItem(at: RationalTime): Triple<Int, TimelineItem, RationalTime>? {
        var cursor = RationalTime.ZERO
        for ((index, item) in spine.withIndex()) {
            val end = cursor + item.duration
            if (cursor <= at && at < end) return Triple(index, item, cursor)
            cursor = end
        }
        return spine.indices.lastOrNull()?.let { Triple(it, spine[it], spineStart(it)) }
    }

    val mediaCoverage: Pair<Int, Int>
        get() {
            val clips = placedItems.filter { it.item.content.mediaRef != null }
            return Pair(clips.count { !it.item.isMissingMedia }, clips.size)
        }

    // ── bounds ─────────────────────────────────────────────────────────────

    /** Media behind the head. Null means unbounded (length not yet known). */
    fun availableHead(item: TimelineItem): RationalTime? = item.sourceIn

    fun availableTail(item: TimelineItem): RationalTime? {
        val ref = item.content.mediaRef ?: return null
        if (ref.sourceDuration.isZero) return null
        return ref.sourceDuration - item.sourceOut
    }

    private fun requireSpineIndex(itemId: String): Int =
        spineIndex(itemId) ?: throw EditException("$itemId is not in the primary storyline")

    private fun assertUnlocked(item: TimelineItem) {
        if (item.isLocked) throw EditException("${item.name} is locked")
    }

    // ── assembly edits ─────────────────────────────────────────────────────

    fun append(item: TimelineItem): MagneticTimeline {
        if (item.duration.isZero || item.duration.isNegative) {
            throw EditException("A clip needs a positive duration")
        }
        val placed = item.copy(lane = 0, offset = RationalTime.ZERO,
                               duration = item.duration.snapped(rate))
        return copy(spine = spine + placed)
    }

    /** Attach a clip to whatever the storyline shows at that moment. */
    fun connect(item: TimelineItem, at: RationalTime, lane: Int): MagneticTimeline {
        if (lane == 0) throw EditException("Lane 0 is the primary storyline — connect above or below it")
        if (item.duration.isZero || item.duration.isNegative) {
            throw EditException("A clip needs a positive duration")
        }
        val snapped = at.snapped(rate)
        val anchor = storylineItem(snapped)
            ?: return copy(spine = listOf(
                TimelineItem.gap(snapped + item.duration).copy(
                    connected = listOf(item.copy(lane = lane, offset = snapped)))))
        val (index, anchorItem, anchorStart) = anchor
        val child = item.copy(lane = lane,
                              offset = (snapped - anchorStart).snapped(rate),
                              duration = item.duration.snapped(rate))
        val updated = anchorItem.copy(connected = anchorItem.connected + child)
        return copy(spine = spine.toMutableList().also { it[index] = updated })
    }

    // ── blade ──────────────────────────────────────────────────────────────

    /**
     * Cut at a point. Connected clips follow the half they sit on.
     *
     * Works on a connected clip as well as a storyline one, because Final Cut's
     * Blade All cuts everything the playhead crosses regardless of lane — a
     * music bed under four shots gets bladed where the playhead is, not where
     * the nearest storyline edit happens to be.
     */
    fun blade(itemId: String, at: RationalTime): MagneticTimeline {
        val index = spineIndex(itemId) ?: return bladeConnected(itemId, at)
        val item = spine[index]
        assertUnlocked(item)

        val (head, tail) = split(item, bladeOffset(item, at, spineStart(index)))
        return copy(spine = spine.toMutableList().also {
            it[index] = head
            it.add(index + 1, tail)
        })
    }

    private fun bladeConnected(itemId: String, at: RationalTime): MagneticTimeline {
        val placed = placed(itemId) ?: throw EditException("No item $itemId in this sequence")
        val item = placed.item
        assertUnlocked(item)

        val into = bladeOffset(item, at, placed.start)
        val (head, rawTail) = split(item, into)
        // The tail hangs off the same anchor, one head-length further along.
        // A connected clip's offset is measured from its anchor's start, so this
        // is the original offset plus the cut, not the absolute cut point.
        val tail = rawTail.copy(offset = item.offset + into)

        var found = false
        fun walk(parent: TimelineItem): TimelineItem {
            if (parent.connected.isEmpty()) return parent
            if (parent.connected.none { it.id == itemId }) {
                return parent.copy(connected = parent.connected.map { walk(it) })
            }
            found = true
            return parent.copy(connected = parent.connected.flatMap { child ->
                if (child.id == itemId) listOf(head, tail) else listOf(walk(child))
            })
        }

        val next = copy(spine = spine.map { walk(it) })
        if (!found) throw EditException("No item $itemId in this sequence")
        return next
    }

    /** How far into the clip the blade lands, or a refusal if it misses. */
    private fun bladeOffset(
        item: TimelineItem,
        at: RationalTime,
        itemStart: RationalTime,
    ): RationalTime {
        val offset = at.snapped(rate) - itemStart
        if (offset.isZero || offset.isNegative || !(offset < item.duration)) {
            throw EditException("The blade point is outside that clip")
        }
        return offset
    }

    /** One clip into two at an offset, each keeping the attachments it covers. */
    private fun split(item: TimelineItem, at: RationalTime): Pair<TimelineItem, TimelineItem> {
        val head = item.copy(
            duration = at,
            connected = item.connected.filter { it.offset < at },
        )
        val tail = item.copy(
            id = TimelineItem.nextId(),
            duration = item.duration - at,
            sourceIn = item.sourceIn + at,
            connected = item.connected
                .filter { !(it.offset < at) }
                .map { it.copy(offset = it.offset - at) },
        )
        return Pair(head, tail)
    }

    // ── removing ─────────────────────────────────────────────────────────

    /** Remove and close the gap. Connected clips go with their anchor. */
    fun rippleDelete(itemId: String): MagneticTimeline {
        val index = requireSpineIndex(itemId)
        assertUnlocked(spine[index])
        return copy(spine = spine.filterIndexed { i, _ -> i != index })
    }

    /** Remove but hold the time — the clip becomes a gap, so nothing desyncs. */
    fun lift(itemId: String): MagneticTimeline {
        val index = requireSpineIndex(itemId)
        val removed = spine[index]
        assertUnlocked(removed)
        return copy(spine = spine.toMutableList().also {
            it[index] = TimelineItem.gap(removed.duration)
        })
    }

    // ── the four trims ─────────────────────────────────────────────────────

    /**
     * Ripple: move one edge and let everything downstream slide. The length of
     * the sequence changes.
     */
    fun rippleTrim(itemId: String, edge: EditEdge, by: RationalTime): MagneticTimeline {
        val index = requireSpineIndex(itemId)
        val current = spine[index]
        assertUnlocked(current)

        val step = by.snapped(rate)
        val newDuration = current.duration - step
        if (newDuration.isZero || newDuration.isNegative) {
            throw EditException("That trim would consume the whole clip")
        }

        val updated = when (edge) {
            EditEdge.HEAD -> {
                if (step.isNegative) {
                    availableHead(current)?.let {
                        if (it < -step) throw EditException("There is no media left to trim into")
                    }
                }
                current.copy(
                    sourceIn = current.sourceIn + step,
                    duration = newDuration,
                    // A connected clip's offset is measured from its anchor's
                    // start, so trimming the head must not drag attachments.
                    connected = current.connected.map { it.copy(offset = it.offset - step) },
                )
            }
            EditEdge.TAIL -> {
                if (step.isNegative) {
                    availableTail(current)?.let {
                        if (it < -step) throw EditException("There is no media left to trim into")
                    }
                }
                current.copy(duration = newDuration)
            }
        }
        return copy(spine = spine.toMutableList().also { it[index] = updated })
    }

    /** Roll: move the edit point between two neighbours. Length unchanged. */
    fun roll(leftItemId: String, by: RationalTime): MagneticTimeline {
        val index = requireSpineIndex(leftItemId)
        if (index + 1 >= spine.size) throw EditException("There is no media left to trim into")
        val left = spine[index]
        val right = spine[index + 1]
        assertUnlocked(left); assertUnlocked(right)

        val step = by.snapped(rate)
        val newLeft = left.duration + step
        val newRight = right.duration - step
        if (newLeft.isZero || newLeft.isNegative || newRight.isZero || newRight.isNegative) {
            throw EditException("That trim would consume the whole clip")
        }
        if (step.isNegative) {
            availableHead(right)?.let { if (it < -step) throw EditException("There is no media left to trim into") }
        } else {
            availableTail(left)?.let { if (it < step) throw EditException("There is no media left to trim into") }
        }
        return copy(spine = spine.toMutableList().also {
            it[index] = left.copy(duration = newLeft)
            it[index + 1] = right.copy(duration = newRight, sourceIn = right.sourceIn + step)
        })
    }

    /** Slip: change which piece of the source plays. Nothing else notices. */
    fun slip(itemId: String, by: RationalTime): MagneticTimeline {
        val index = requireSpineIndex(itemId)
        val current = spine[index]
        assertUnlocked(current)

        val step = by.snapped(rate)
        var newIn = current.sourceIn + step
        if (newIn.isNegative) newIn = RationalTime.ZERO
        current.content.mediaRef?.let { ref ->
            if (!ref.sourceDuration.isZero) {
                val latest = ref.sourceDuration - current.duration
                if (latest < newIn) newIn = RationalTime.max(RationalTime.ZERO, latest)
            }
        }
        return copy(spine = spine.toMutableList().also { it[index] = current.copy(sourceIn = newIn) })
    }

    /** Slide: move a clip along while its neighbours absorb the difference. */
    fun slide(itemId: String, by: RationalTime): MagneticTimeline {
        val index = requireSpineIndex(itemId)
        if (index == 0 || index + 1 >= spine.size) {
            throw EditException("There is no media left to trim into")
        }
        assertUnlocked(spine[index])
        val before = spine[index - 1]
        val after = spine[index + 1]

        val step = by.snapped(rate)
        val newBefore = before.duration + step
        val newAfter = after.duration - step
        if (newBefore.isZero || newBefore.isNegative || newAfter.isZero || newAfter.isNegative) {
            throw EditException("That trim would consume the whole clip")
        }
        if (step.isNegative) {
            availableHead(after)?.let { if (it < -step) throw EditException("There is no media left to trim into") }
        } else {
            availableTail(before)?.let { if (it < step) throw EditException("There is no media left to trim into") }
        }
        return copy(spine = spine.toMutableList().also {
            it[index - 1] = before.copy(duration = newBefore)
            it[index + 1] = after.copy(duration = newAfter, sourceIn = after.sourceIn + step)
        })
    }

    // ── takes ──────────────────────────────────────────────────────────────

    fun addTake(take: Take, itemId: String, select: Boolean = true): MagneticTimeline =
        mapItem(itemId) { item ->
            val audition = item.audition ?: Audition()
            val selectedId = if (select || audition.selectedId == null) take.id else audition.selectedId
            item.copy(
                audition = audition.copy(alternatives = audition.alternatives + take, selectedId = selectedId),
                provenance = if (select) Provenance(take.id, take.toolId, take.cost, take.prompt)
                             else item.provenance,
                content = if (select) pointAt(item.content, take.mediaUrl) else item.content,
            )
        }

    /** Choosing a take has to change the picture, not just the price. */
    fun selectTake(takeId: String, itemId: String): MagneticTimeline {
        val existing = item(itemId) ?: throw EditException("No item $itemId in this sequence")
        val take = existing.audition?.alternatives?.firstOrNull { it.id == takeId }
            ?: throw EditException("No take $takeId on this clip")
        return mapItem(itemId) { item ->
            item.copy(
                audition = item.audition?.copy(selectedId = takeId),
                provenance = Provenance(take.id, take.toolId, take.cost, take.prompt),
                content = pointAt(item.content, take.mediaUrl),
            )
        }
    }

    private fun pointAt(content: ItemContent, url: String?): ItemContent {
        if (url.isNullOrEmpty()) return content
        val ref = content.mediaRef ?: return content
        return ItemContent.Media(ref.copy(url = url))
    }

    // ── linking rendered footage ───────────────────────────────────────────

    /**
     * Point clips at footage a run actually produced. A shot split to fit a
     * vendor's per-clip ceiling comes back as `S001-0004#2`, so the lookup
     * falls back to the part before the `#`.
     */
    fun linkMedia(renders: Map<String, String>): Pair<MagneticTimeline, Int> {
        if (renders.isEmpty()) return Pair(this, 0)
        var linked = 0
        fun link(item: TimelineItem): TimelineItem {
            var updated = item
            val ref = item.content.mediaRef
            if (ref != null) {
                val base = ref.assetId.substringBefore('#')
                val url = renders[ref.assetId] ?: renders[base]
                if (url != null) {
                    updated = updated.copy(content = ItemContent.Media(ref.copy(url = url)))
                    linked += 1
                }
            }
            if (updated.connected.isNotEmpty()) {
                updated = updated.copy(connected = updated.connected.map { link(it) })
            }
            return updated
        }
        return Pair(copy(spine = spine.map { link(it) }), linked)
    }

    // ── housekeeping ───────────────────────────────────────────────────────

    private fun mapItem(itemId: String, transform: (TimelineItem) -> TimelineItem): MagneticTimeline {
        var found = false
        fun walk(item: TimelineItem): TimelineItem {
            var updated = if (item.id == itemId) { found = true; transform(item) } else item
            if (updated.connected.isNotEmpty()) {
                updated = updated.copy(connected = updated.connected.map { walk(it) })
            }
            return updated
        }
        val next = copy(spine = spine.map { walk(it) })
        if (!found) throw EditException("No item $itemId in this sequence")
        return next
    }

    /** Collapse consecutive gaps and drop zero-length debris. */
    fun tidy(): MagneticTimeline {
        val cleaned = mutableListOf<TimelineItem>()
        for (item in spine) {
            if (item.duration.isZero || item.duration.isNegative) continue
            val last = cleaned.lastOrNull()
            if (item.content.isGap && item.connected.isEmpty() &&
                last != null && last.content.isGap && last.connected.isEmpty()) {
                cleaned[cleaned.size - 1] = last.copy(duration = last.duration + item.duration)
                continue
            }
            cleaned += item
        }
        while (cleaned.lastOrNull()?.let { it.content.isGap && it.connected.isEmpty() } == true) {
            cleaned.removeAt(cleaned.size - 1)
        }
        return copy(spine = cleaned)
    }

    /** Problems that are editor bugs rather than user errors. */
    fun validate(): List<String> {
        val problems = mutableListOf<String>()
        for (item in spine) {
            if (item.duration.isNegative || item.duration.isZero) {
                problems += "${item.name} has no duration"
            }
            if (item.sourceIn.isNegative) {
                problems += "${item.name} starts before the head of its source"
            }
            item.content.mediaRef?.let { ref ->
                if (!ref.sourceDuration.isZero && ref.sourceDuration < item.sourceOut) {
                    problems += "${item.name} reads past the end of its source"
                }
            }
            for (child in item.connected) {
                if (child.lane == 0) problems += "${child.name} is connected but sits in lane 0"
            }
        }
        val seen = mutableSetOf<String>()
        for (placed in placedItems) {
            if (!seen.add(placed.item.id)) problems += "${placed.item.name} appears twice"
        }
        return problems
    }
}

enum class EditEdge { HEAD, TAIL }
