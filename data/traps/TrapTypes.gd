class_name TrapTypes
extends RefCounted
## The kinds of room trap code names by hand: the basic trap, which a room trap placed without a kind is. Every kind
## is in `Catalog.trap_types()`. Treat this as a constant.

static var BASIC: TrapType = Catalog.trap_types().find(&"basic") as TrapType
