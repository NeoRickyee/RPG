@tool
class_name BalanceConfig
extends Resource
## Every tuning number that is the same for the whole game (`default_balance.tres`), in one group per system that
## reads it (`scripts/balance/`): a system reads `balance.<group>.<field>`, and a test swaps one group. All of them are
## playtest placeholders. What differs per kind of enemy is in its `EnemyType` file, and an item's numbers in its own
## file.

@export var mana: ManaBalance = ManaBalance.new()
@export var collapse: CollapseBalance = CollapseBalance.new()
@export var pins: PinBalance = PinBalance.new()
@export var fights: FightBalance = FightBalance.new()
@export var judgement: JudgementBalance = JudgementBalance.new()
@export var heroine: HeroineBalance = HeroineBalance.new()
@export var noise: NoiseBalance = NoiseBalance.new()
@export var vision: VisionBalance = VisionBalance.new()
@export var pace: PaceBalance = PaceBalance.new()
@export var campaign: CampaignBalance = CampaignBalance.new()
