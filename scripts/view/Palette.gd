class_name Palette
extends RefCounted
## The colours of the tactical view that mean something, each in one place. A colour used once for looks stays
## where it is used.

const ALLY := Color("#00E5FF") ## Her, what she is about to do, and what is his to use (dash target, camera)
const ALLY_FAST := Color("#72EFDD") ## Her two-tile move
const HELD := Color("#F72585") ## Her while pinned or collapsed
const THREAT := Color("#FF2A3C") ## An enemy, its vision and the tiles it watches
const SUSPICION := Color("#FFD166") ## An enemy that noticed something (`?`)
const SCENT := Color("#D500F9") ## Her scent, an enemy following it, contamination
const INTENT := Color("#FF9E00") ## Where an enemy is going
const FIRE := Color("#FF6D00")
