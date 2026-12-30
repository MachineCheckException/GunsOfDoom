extends RefCounted
## marks[0] is the case or its last confirmed position. A and B never move.
enum { DEPOT, DROPPED, TRANSIT, EXTRACT_A, EXTRACT_B, BLOCK_A, BLOCK_B, OUT }
const SITES := ["A", "B"]
const NAMES := ["Насосная", "Галерея"]
const SECONDS := [8, 6]
const RADIUS := 2.2

static func site(stage: int) -> int:
	if stage in [EXTRACT_A, EXTRACT_B]:
		return stage - EXTRACT_A
	if stage in [BLOCK_A, BLOCK_B]:
		return stage - BLOCK_A
	return -1

static func blocked(stage: int) -> bool:
	return stage in [BLOCK_A, BLOCK_B]
