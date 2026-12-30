#include <amxmodx>
#include <amxmisc>
#include <engine>
#include <fakemeta>
#include <hamsandwich>
#include <xs>
#include <zl_scorpion>

#define NAME		"[CSO] Revenant"
#define AUTHOR		"Alexander.3/Evolution"
#pragma tabsize 0

#define PLAYER_HP
//#define NEW_SEARCH

static Revenant
static PlayerSelect
static dash_num
static bool: dashs
static g_pipe[4]
static g_button[4]
static Float:g_health
static bool:g_pipe_bool[4]
static VictimID
static Float:timer_step

enum _: (+=1)
{
	wait = 1,
	idle,
	walk,
	run,
	dash_ready,
	dash_start,
	dash_end,
	attack,
	fireball,
	fireball2,
	attack4,
	attack5,
	burning,
	burning2,
	groggy,
	death	
}

enum _: (+=1)
{
	Idle = 1,
	Walk,
	Ball,
	AOE,
	DASH,
	AP,
	Attack
}
static Ability
static const Resource[][] = 
{
	"models/zl/npc/revenant/fireball.mdl",		// 0
	"sprites/zl/npc/revenant/flame.spr",		// 1 
	"sprites/zl/npc/revenant/exploision.spr",				// 2
	"sprites/zl/npc/revenant/exploision.spr",				// 3
	"sprites/zl/npc/revenant/healthbar1.spr",		// 3
	"sprites/zl/npc/revenant/oxigen.spr",		//
	"sprites/shockwave.spr",			// 6
	"sprites/blood.spr",				// 7
	"sprites/bloodspray.spr"			// 8
}

static const RevenantMdl[] = "models/zl/npc/revenant/revenant.mdl"
static g_Resource[sizeof Resource]
static Float: AP_Origin[][] =
{
	{1590.967407,-1810.552856,751.696899},
	{1590.338500,-1992.952758,751.696899},
	{1589.705078,-2176.652587,751.696899},
	{1589.103759,-2351.052490,751.696899},
	{1588.567749,-2506.502441,751.696899},
	{1549.828491,-2663.687500,751.696899},
	{1229.912109,-2686.103271,751.696899},
	{1229.543212,-2438.775146,751.696899},
	{1224.658325,-2171.621093,751.696899},
	{1218.594848,-1888.235473,751.696899},
	{1213.404174,-1645.637573,751.696899},
	{1507.335327,-1651.360595,751.696899},
	{952.875488,-1688.719970,751.696899},
	{952.986389,-1891.348999,751.696899},
	{949.764953,-2171.332031,751.696899},
	{955.304870,-2463.259521,751.696899},
	{855.158874,-2691.847167,751.696899},
	{645.464111,-2705.793457,751.696899},
	{645.943847,-2424.045166,751.696899},
	{642.784484,-2160.360107,751.696899},
	{636.424743,-1881.531005,751.696899}, 
	{631.852844,-1686.134765,751.696899}
}
static const SoundList[][] =
{
	"zl/npc/zombie_scenario_ready.mp3",		// 0
	"zl/npc/scenario_rush.mp3",			// 1
	"zl/npc/revenant/revenant_ball_explode.wav",	// 2
	"zl/npc/revenant/revenant_scene_appear.wav",	// 3
	"zl/npc/revenant/revenant_zbs_attack1.wav",	// 4
	"zl/npc/revenant/revenant_zbs_attack4.wav",	// 5
	"zl/npc/revenant/revenant_zbs_attack5.wav",	// 6
	"zl/npc/revenant/revenant_zbs_attack4.wav",	//7
	"zl/npc/revenant/revenant_zbs_attack5.wav",	// 8
    "zl/npc/revenant/revenant_zbs_death.wav",		// 7
	"zl/npc/revenant/revenant_zbs_fireball1.wav",	// 8
	"zl/npc/revenant/revenant_zbs_fireball2.wav",	// 9	
	"zl/npc/revenant/revenant_zbs_groggy.wav",		// 10
	"zl/npc/revenant/revenant_zbs_idle1.wav",		// 11
	"zl/npc/revenant/revenant_zbs_ready.wav"		// 12
}

static  cvar_tability, cvar_hp_boss, cvar_dmg_turret,
	cvar_speed, cvar_dmg_dash, cvar_dmg_expl
	
public plugin_init()
{
	register_plugin(NAME, VERSION, AUTHOR)
	
	if(zl_boss_map() != 4) {
	pause("ad")
	return
	}
	
	RegisterHam(Ham_Use, "func_button", "AP_Button")
	RegisterHam(Ham_TakeDamage, "info_target", "R_TakeDamage", 0)
	RegisterHam(Ham_TraceAttack, "info_target", "R_TraceAttack", 0)
	RegisterHam(Ham_Killed, "info_target", "Hook_Killed")
	RegisterHam(Ham_Killed, "player", "Hook_Killed", 1)
	
	register_think("RevenantBoss", "Think_Revenant")
	register_think("Revenant_HealthBar", "think_healthbar")
	register_think("APO_BALL", "Think_Ball")
	register_think("eBall_left", "Ball_Think_Left")
	register_think("eBall_right", "Ball_Think_Right")
	register_think("Fire_boss", "FireThink_boss")
	register_touch("RevenantBoss", "player", "Touch_RevenantP")
	register_touch("eBall_left", "*", "Ball_Touch")
	register_touch("eBall_right", "*", "Ball_Touch")
	register_touch("RevenantBoss", "*", "Touch_Revenant")
	register_touch("APO_BALL", "*", "Ball_AP_Touch")
	
	Map_Event()
}

public zl_timer(timer, prepare) {
	static bool:boss_spawn = false, hp
	if (prepare == 1) {
	    set_pev(hp, pev_effects, pev(hp, pev_effects) & ~EF_NODRAW)
	    client_cmd(0, "mp3 play ^"sound/%s^"", SoundList[1])
		set_pev(Revenant, pev_movetype, MOVETYPE_PUSHSTEP)
		set_pev(Revenant, pev_deadflag, DEAD_NO)
		set_pev(Revenant, pev_takedamage, DAMAGE_YES)
		set_pev(Revenant, pev_nextthink, get_gametime() + 0.1)
		#if defined PLAYER_HP
	    set_pev(Revenant, pev_max_health, float(PlayerHp(cvar_hp_boss)))
	    set_pev(Revenant, pev_health, float(PlayerHp(cvar_hp_boss)))
		#else
		set_pev(Revenant, pev_health, float(cvar_hp_boss))
		set_pev(Revenant, pev_max_health, float(cvar_hp_boss))
		#endif
		Ability = DASH
	}
	
	if (!boss_spawn) {
		// Boss
		MakeEffects()
		Revenant = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "info_target"))
	    engfunc(EngFunc_SetModel, Revenant, RevenantMdl)
	    engfunc(EngFunc_SetSize, Revenant, Float:{ -32.0, -32.0, -36.0}, Float:{  32.0,  32.0,  96.0 })
	    engfunc(EngFunc_SetOrigin, Revenant, Float:{1033.068969,-2152.804687,4.031250})
		client_cmd(0, "mp3 play ^"sound/%s^"", SoundList[0])
		
		
	   set_pev(Revenant, pev_classname, "RevenantBoss")	
	   set_pev(Revenant, pev_deadflag, DEAD_RESPAWNABLE)
	   set_pev(Revenant, pev_takedamage, DAMAGE_NO)
	   set_pev(Revenant, pev_solid, SOLID_SLIDEBOX)
	   set_pev(Revenant, pev_movetype, MOVETYPE_TOSS)
	   RSound(Revenant, 3)
	   Anim(Revenant, wait)
	   
	// HpBar
        static Float: Origin[3]
		hp = create_entity("info_target")
		set_pev(hp, pev_classname, "Revenant_HealthBar")
		pev(Revenant, pev_origin, Origin)
	    Origin[2] += 170.0
	    engfunc(EngFunc_SetOrigin, hp, Origin)
		engfunc(EngFunc_SetModel, hp, Resource[4])
		set_pev(hp, pev_movetype, MOVETYPE_FOLLOW)
		set_pev(hp, pev_effects, EF_NODRAW)
		set_pev(hp, pev_scale, 0.5)
		
		set_pev(Revenant, pev_nextthink, get_gametime() + 12.0)
		set_pev(hp, pev_nextthink, get_gametime() + 0.1)
		boss_spawn = !boss_spawn
	}
}


public Think_Revenant(Ent)
{

	static Float:AbilityThink
	if (AbilityThink <= get_gametime()) {
		AbilityThink = get_gametime() + (cvar_tability)
		BossAbility()
	}
	static one
	if(pev(Ent, pev_deadflag) == DEAD_DYING) return
	if (GetAliveCount() == 0) {
		set_pev(Ent, pev_nextthink, get_gametime() + 1.0)
		return
	}
	
	switch(Ability)
	{
		case Idle:
		{
			if(!one)
			{
				Anim(Ent, idle)
				one = true
			}
			set_pev(Ent, pev_movetype, MOVETYPE_PUSHSTEP)
			set_pev(Ent, pev_nextthink, get_gametime() + 0.1)
		}
		case Walk:
		{
			if(!one)
			{
				set_pev(Ent, pev_movetype, MOVETYPE_PUSHSTEP)
				set_pev(Ent, pev_sequence, walk)
				set_pev(Ent, pev_animtime, halflife_time())
				set_pev(Ent, pev_framerate, 1.9)
				one = true
			}
			if(timer_step < get_gametime()) { if(fm_get_ent_speed(Ent) && (pev(Ent, pev_flags) & FL_ONGROUND)) { RSound(0, 14); timer_step = get_gametime() + 1.0; }}
			static Float:Origin[3], Float:Origin2[3], Float:Vector[3], Float:Angle[3]
			pev(Ent, pev_origin, Origin)
			if(!is_user_alive(PlayerSelect))
			{
				PlayerSelect = GetRandomAlive(random_num(1, GetAliveCount()))
				set_pev(Ent, pev_nextthink, get_gametime() + 0.1)
				return
			}
			pev(PlayerSelect, pev_origin, Origin2)
			xs_vec_sub(Origin2, Origin, Vector)
			vector_to_angle(Vector, Angle)
			new Float:num = floatsqroot(float(cvar_speed)*float(cvar_speed) / (Vector[0]*Vector[0] + Vector[1]*Vector[1] + Vector[2]*Vector[2]))
			Vector[0] *= num
			Vector[1] *= num
			if(Vector[2] > 0)
				Vector[2] = 0.0
			else
				Vector[2] *= num
			set_pev(Ent, pev_velocity, Vector)
			Angle[0] = 0.0
			Angle[2] = 0.0
			set_pev(Ent, pev_angles, Angle)
			set_pev(Ent, pev_nextthink, get_gametime() + 0.1)
		}
		case Ball:
		{
			ball()
			//PlayerSelect = GetRandomAlive(random_num(1, GetAliveCount()))
			RSound(Ent, 10)
			Ability = Walk
			set_pev(Ent, pev_nextthink, get_gametime() + 4.0)
			one = false
		}
		case AOE:
		{
			static Float:Origin[3], num
			switch(num)
			{
				case 0:
				{
					Anim(Ent, attack4)
					RSound(Ent, 5)
					set_pev(Ent, pev_nextthink, get_gametime() + 0.5)
					num++
					return
				}
				case 1:
				{
					get_position(Ent, -60.0, 0.0, 5.0, Origin)
					expl(Origin, 1, {253, 233, 16})
					get_position(Ent, 60.0, 0.0, 5.0, Origin)
					expl(Origin, 1, {253, 233, 16})
					get_position(Ent, 0.0, -60.0, 5.0, Origin)
					expl(Origin, 1, {253, 233, 16})
					get_position(Ent, 0.0, 60.0, 5.0, Origin)
					expl(Origin, 1, {253, 233, 16})
					set_pev(Ent, pev_nextthink, get_gametime() + 0.3)
					num++
					return
				}
				case 2:
				{
					get_position(Ent, -120.0, 0.0, 5.0, Origin)
					expl(Origin, 1, {253, 233, 16})
					get_position(Ent, 120.0, 0.0, 5.0, Origin)
					expl(Origin, 1, {253, 233, 16})
					get_position(Ent, 0.0, -120.0, 5.0, Origin)
					expl(Origin, 1, {253, 233, 16})
					get_position(Ent, 0.0, 120.0, 5.0, Origin)
					expl(Origin, 1, {253, 233, 16})
					set_pev(Ent, pev_nextthink, get_gametime() + 0.3)
					num++
					return
				}
				case 3:
				{
					get_position(Ent, -180.0, 0.0, 5.0, Origin)
					expl(Origin, 1, {253, 233, 16})
					get_position(Ent, 180.0, 0.0, 5.0, Origin)
					expl(Origin, 1, {253, 233, 16})
					get_position(Ent, 0.0, -180.0, 5.0, Origin)
					expl(Origin, 1, {253, 233, 16})
					get_position(Ent, 0.0, 180.0, 5.0, Origin)
					expl(Origin, 1, {253, 233, 16})
					num = 0
				}
			}
			one = false
			Ability = Walk
			PlayerSelect = GetRandomAlive(random_num(1, GetAliveCount()))
			set_pev(Ent, pev_nextthink, get_gametime() + 1.2)
		}
		case DASH:
		{
			static Float:Vector[3], Float:Angle[3]
			static Float:Origin[3], Float:Origin2[3], index
			switch(dash_num)
			{
				case 0:
				{
					dashs = true
					index = GetRandomAlive(random_num(1, GetAliveCount()))
					Anim(Ent, dash_ready)
					RSound(Ent, 14)
					pev(Ent, pev_origin, Origin)
					pev(index, pev_origin, Origin2)
					xs_vec_sub(Origin2, Origin, Vector)
					vector_to_angle(Vector, Angle)
					set_pev(Ent, pev_angles, Angle)
					set_pev(Ent, pev_nextthink, get_gametime() + 1.5)
					set_pev(Ent, pev_movetype, MOVETYPE_NONE)
					dash_num++
					return
				}
				case 1:
				{
					Anim(Ent, dash_start)
					xs_vec_normalize(Vector, Vector)
					xs_vec_mul_scalar(Vector, 1000.0, Vector)
					set_pev(Ent, pev_velocity, Vector)
					set_pev(Ent, pev_nextthink, get_gametime() + 0.1)
					set_pev(Ent, pev_movetype, MOVETYPE_PUSHSTEP)
					dash_num++
					return
				}
				case 2..100:
				{
					set_pev(Ent, pev_velocity, Vector)
					set_pev(Ent, pev_nextthink, get_gametime() + 0.1)
					dash_num++
					return
				}
				case 101:
				{
					set_pev(Ent, pev_movetype, MOVETYPE_NONE)
					Anim(Ent, dash_end)
					dashs = false
				}

			}
			dash_num = 0
			one = false
			Ability = Walk
			PlayerSelect = GetRandomAlive(random_num(1, GetAliveCount()))
			set_pev(Ent, pev_nextthink, get_gametime() + 0.7)
		}
		case AP:
		{
			static randoms, g_pipe_num, bool:stunn, bool:waiting
			switch(g_pipe_num)
			{
				case 0:
				{
					set_pev(Ent, pev_movetype, MOVETYPE_PUSHSTEP)
					set_pev(Ent, pev_sequence, walk)
					set_pev(Ent, pev_animtime, halflife_time())
					set_pev(Ent, pev_framerate, 1.9)
					randoms = random(charsmax(g_pipe))
					switch(randoms)
					{
						case 0: g_pipe_bool[0] = true
						case 1: g_pipe_bool[1] = true
						case 2: g_pipe_bool[2] = true
						case 3: g_pipe_bool[3] = true
					}
					set_rendering(g_pipe[randoms], kRenderGlow, 255, 255, 255, kRenderFxFadeSlow, 150)
					g_pipe_num++
					set_pev(Ent, pev_nextthink, get_gametime() + 0.2)
					return
				}
				case 1:
				{
					static Float:Origin[3], Float:Vector[3], Float:len, Float:Angle[3]
					pev(Ent, pev_origin, Origin)
					xs_vec_sub(Float:{1086.415649,-2173.373291,4.031250}, Origin, Vector)
					vector_to_angle(Vector, Angle)
					len = xs_vec_len(Vector)
					xs_vec_normalize(Vector, Vector)
					xs_vec_mul_scalar(Vector, 250.0, Vector)
					Vector[2] = 0.0
					set_pev(Ent, pev_velocity, Vector)
					set_pev(Ent, pev_angles, Angle)
					if(timer_step < get_gametime()) { if(fm_get_ent_speed(Ent) && (pev(Ent, pev_flags) & FL_ONGROUND)) { RSound(Ent, 13); timer_step = get_gametime() + 1.0; }}
					if(len <= 60)
					{
						if(!waiting)
						{
							Anim(Ent, Idle)
							waiting = true
						}
						g_pipe_num++
						set_pev(Ent, pev_nextthink, get_gametime() + 5.0)
						return
					}
					set_pev(Ent, pev_nextthink, get_gametime() + 0.1)
					return
				}
				case 2:
				{
					set_rendering(g_pipe[randoms])
					if(g_pipe_bool[0] || g_pipe_bool[1] || g_pipe_bool[2] || g_pipe_bool[3])
					{
						set_pev(Ent, pev_nextthink, get_gametime() + 1.0)
						g_pipe_num += 59
						return
					}
					set_pev(Ent, pev_nextthink, get_gametime() + 1.0)
					g_pipe_num++
					return
				}
				case 3..60:
				{
					static Float:Origin[sizeof g_pipe][3], Float:Vector[sizeof g_pipe][3]
					if(!stunn)
					{
						RSound(Ent, 12)
						Anim(Ent, groggy)
						stunn = true
					}
					Origin[0] = Float:{584.838378,-2680.957031,138.788101}
					Origin[1] = Float:{587.256896,-1677.636108,142.926071} 
					Origin[2] = Float:{1595.600830,-1671.768554,138.289916} 
					Origin[3] = Float:{1588.662597,-2679.555664,139.241668} 
					for(new i = 0; i <= charsmax(g_pipe); i++)
					{
						xs_vec_sub(Float:{1086.415649,-2173.373291,4.031250}, Origin[i], Vector[i])
						xs_vec_normalize(Vector[i], Vector[i])
						xs_vec_mul_scalar(Vector[i], 1200.0, Vector[i])
						oxigen_ap(Origin[i], Vector[i])
					}
					if(g_pipe_num < 60)
						g_pipe_num++
					else
						g_pipe_num += 150	// Fucking Bitch
					set_pev(Ent, pev_nextthink, get_gametime() + 0.1)
					return
				}
				case 61: 
				{
					static num, ap_ball, Float:Origin_ball[3], Float:Origin_ball2[3], Fire//, Float:Coord
					if(pev_valid(Fire) && pev_valid(ap_ball))
					{
						pev(ap_ball, pev_origin, Origin_ball2)
						Color(Origin_ball2, 5, 20, {15, 0, 0})
						Origin_ball2[2] += 50.0
						engfunc(EngFunc_SetOrigin, Fire, Origin_ball2)
					}
					switch(num)
					{
						case 0:
						{
							static Float:Angle[3]
							Anim(Ent, attack5)
							RSound(Ent, 6)
							ap_ball = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "info_target"))
							engfunc(EngFunc_SetModel, ap_ball, Resource[0])
							engfunc(EngFunc_SetSize, ap_ball, Float:{ -1.0, -1.0, -1.0}, Float:{  1.0,  1.0,  1.0 })
							get_position(Ent, 90.0, 0.0, 20.0, Origin_ball)
							engfunc(EngFunc_SetOrigin, ap_ball, Origin_ball)
							pev(Revenant, pev_angles, Angle)
							set_pev(ap_ball, pev_solid, SOLID_BBOX)
							set_pev(ap_ball, pev_movetype, MOVETYPE_FLY)
							set_pev(ap_ball, pev_angles, Angle)
							
							Fire = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "env_sprite"))
							engfunc(EngFunc_SetModel, Fire, Resource[1])
							entity_set_int(Fire, EV_INT_rendermode, 5)
							entity_set_float(Fire, EV_FL_renderamt, 15.0)
							entity_set_float(Fire, EV_FL_scale, 0.5)
							entity_set_int(Fire, EV_INT_movetype, MOVETYPE_FOLLOW)
							set_pev(Fire, pev_framerate, 5.0)
							dllfunc(DLLFunc_Spawn, Fire)							
							
							set_pev(Ent, pev_nextthink, get_gametime() + 0.1)
							num++
							return
						}
						case 1..17:
						{
							//Coord += 10.0
							get_position(ap_ball, 0.0, 0.0, 12.0, Origin_ball)
							engfunc(EngFunc_SetOrigin, ap_ball, Origin_ball)
							set_pev(Ent, pev_nextthink, get_gametime() + 0.1)
							num++
							return
						}
						case 18:
						{
							set_pev(Ent, pev_nextthink, get_gametime() + 1.0)
							num++
							return
						}
						case 19..26:
						{
							get_position(ap_ball, -10.0, 0.0, -20.0, Origin_ball)
							engfunc(EngFunc_SetOrigin, ap_ball, Origin_ball)
							set_pev(Ent, pev_nextthink, get_gametime() + 0.1)
							num++
							return
						}
						case 27..30:
						{
							get_position(ap_ball, 25.0, 0.0, -22.0, Origin_ball)
							engfunc(EngFunc_SetOrigin, ap_ball, Origin_ball)
							set_pev(Ent, pev_nextthink, get_gametime() + 0.1)
							num++
							return
						}
						case 31:
						{	
							static Float:Orig[3]
							// Largest ring
							pev(ap_ball, pev_origin, Orig)
							engfunc(EngFunc_MessageBegin, MSG_PVS, SVC_TEMPENTITY, Orig, 0)
							write_byte(TE_BEAMCYLINDER) // TE id
							engfunc(EngFunc_WriteCoord, Orig[0]) // x
							engfunc(EngFunc_WriteCoord, Orig[1]) // y
							engfunc(EngFunc_WriteCoord, Orig[2]-10.0) // z
							engfunc(EngFunc_WriteCoord, Orig[0]) // x axis
							engfunc(EngFunc_WriteCoord, Orig[1]) // y axis
							engfunc(EngFunc_WriteCoord, Orig[2]+1000.0) // z axis
							write_short(g_Resource[6]) // sprite
							write_byte(0) // startframe
							write_byte(0) // framerate
							write_byte(5) // life (4)
							write_byte(50) // width (20)
							write_byte(0) // noise
							write_byte(255) // red
							write_byte(0) // green
							write_byte(240) // blue
							write_byte(40) // brightness
							write_byte(0) // speed
							message_end()
							
							engfunc(EngFunc_RemoveEntity, Fire)
							engfunc(EngFunc_RemoveEntity, ap_ball)
							
							num = 0
							g_pipe_num++
							set_pev(Ent, pev_nextthink, get_gametime() + 1.0)
							return
						}
					}
				}
				case 62..150:
				{
					set_rendering(g_pipe[randoms])
					set_pev(Ent, pev_nextthink, get_gametime() + 0.1)
					AP_Ball()
					g_pipe_num++
					return
				}	
			}
			g_pipe_num = 0
			Ability = Walk
			one = false
			stunn = false
			waiting = false
			for(new i = 0; i <= charsmax(g_pipe); i++)
				g_pipe_bool[i] = false
			PlayerSelect = GetRandomAlive(random_num(1, GetAliveCount()))
			set_pev(Ent, pev_nextthink, get_gametime() + 1.0)			
		}
		case Attack:
		{
			static num
			switch(num)
			{
				case 0:
				{
					set_pev(Ent, pev_movetype, MOVETYPE_NONE)
					Anim(Ent, attack)
					RSound(Ent, 4)
					set_pev(Ent, pev_nextthink, get_gametime() + 1.0)
					num++
					return
				}
				case 1:
				{
					static Float:Origins[3], Float:Len, Float:Vectors[3], Float:Velocity[3], Float:WOrigin[3]
					pev(Ent, pev_origin, Origins)
					pev(VictimID, pev_origin, WOrigin)
					xs_vec_sub(WOrigin, Origins, Velocity)
					xs_vec_sub(Origins, WOrigin, Vectors)
					Len = xs_vec_len(Vectors)
					if(Len <= 250)
					{
						xs_vec_normalize(Velocity, Velocity)
						Velocity[2] = 0.5
						xs_vec_mul_scalar(Velocity, 1000.0, Velocity)
						set_pev(VictimID, pev_velocity, Velocity)
						ExecuteHamB(Ham_TakeDamage, VictimID, 0, VictimID, float(cvar_dmg_turret), DMG_BULLET)
					}
					num++
					set_pev(Ent, pev_nextthink, get_gametime() + 0.5)
					return
				}
			}
			num = 0
			one = 0
			Ability = Walk
			set_pev(Ent, pev_nextthink, get_gametime() + 0.8)
		}
	}
}

public think_healthbar( e ) {
	if (!pev_valid(e))
		return
		
	if (pev(Revenant, pev_deadflag) == DEAD_DYING) {
		engfunc(EngFunc_RemoveEntity, e)
		return
	}

	static Float:hp_current, Float:hp_maximum, Float:percent, Float:Origin[3]
	pev(Revenant, pev_origin, Origin)
	Origin[2] += 170.0
	set_pev(e, pev_origin, Origin)
	pev(Revenant, pev_max_health, hp_maximum)
	pev(Revenant, pev_health, hp_current)
	percent = 100 - hp_current * 100.0 / hp_maximum
	
	set_pev(e, pev_frame, percent)
	set_pev(e, pev_nextthink, get_gametime() + 0.1)
}

public FireThink_boss(ent)
{
	if (!pev_valid(ent)) return
	if (pev(Revenant, pev_deadflag) == DEAD_DYING) {
		engfunc(EngFunc_RemoveEntity, ent)
		return
	}
	static Float:Origins[3]
	pev(Revenant, pev_origin, Origins)
	Origins[2] += 100.0
	set_pev(ent, pev_origin, Origins)
	set_pev(ent, pev_nextthink, get_gametime() + 0.1)
}

public Touch_RevenantP(Ent, WorldEnt)
	if(Ability == Walk)
	{
		VictimID = WorldEnt
		Ability = Attack
	}
	
	
BossAbility() {	
	if(Ability != Walk) return
	switch (random(5)) {
		case 1: Ability = Ball
		case 2: Ability = AP
		case 3: Ability = DASH
		case 4: Ability = AOE
		case 5: Ability = AP
	}
}

public AP_Ball()
{
	new AP_Balls = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "info_target"))
	engfunc(EngFunc_SetModel, AP_Balls, Resource[0])
	engfunc(EngFunc_SetOrigin, AP_Balls, AP_Origin[random(charsmax(AP_Origin))])
	engfunc(EngFunc_SetSize, AP_Balls, Float:{ -1.0, -1.0, -1.0}, Float:{  1.0,  1.0,  1.0 })
	set_pev(AP_Balls, pev_classname, "APO_BALL")
	set_pev(AP_Balls, pev_solid, SOLID_BBOX)
	set_pev(AP_Balls, pev_movetype, MOVETYPE_FLY)
	set_pev(AP_Balls, pev_nextthink, get_gametime() + 0.1)
}

public Think_Ball(Ent)
	if(pev_valid(Ent))
	{
		static Float:Origin[3]
		set_pev(Ent, pev_velocity, {0.0, 0.0, -1500.0})
		pev(Ent, pev_origin, Origin)
		Color(Origin, 5, 2, {150, 0, 23})
		trail(Ent, 1)
		set_pev(Ent, pev_nextthink, get_gametime() + 0.1)
	}

public Ball_AP_Touch(Ent, WorldEnt)
{
	if(!pev_valid(Ent)) return
	static Float:Origin[3]
	pev(Ent, pev_origin, Origin)
	Origin[2] += 70.0
	expl(Origin, 0, {255, 0, 0})
	RSound(Ent, 2)
	engfunc(EngFunc_RemoveEntity, Ent)
}

public Touch_Revenant(ent, went)
{
	if(!dashs) return
	if(!pev_valid(ent)) return
	static Float:Origin[3], victim = -1
	pev(ent, pev_origin, Origin)
	if(TraceCheckCollides(Origin, 100.0))
	{
		while((victim = engfunc(EngFunc_FindEntityInSphere, victim, Origin, 200.0)) != 0)
		{
			if(0 < victim <= get_maxplayers() && is_user_alive(victim))
			{
				ExecuteHamB(Ham_TakeDamage, victim, 0, victim, float(cvar_dmg_dash), DMG_SONIC)
				ScreenShake(victim, ((1<<12) * 8), ((2<<12) * 7))
				ScreenFade(victim, 6, 255, 0, 0, 90)
				message_begin(MSG_ONE_UNRELIABLE, get_user_msgid("Damage"), {0,0,0}, victim)
				write_byte(0)
				write_byte(100)
				write_long((1<<1))
				engfunc(EngFunc_WriteCoord, Origin[0])
				engfunc(EngFunc_WriteCoord, Origin[1])
				engfunc(EngFunc_WriteCoord, Origin[2])
				message_end()
			}
		}
		dash_num = 101
	}
}

public ball()
{
	new Float:Origin[3], Float:Angle[3], Float:pOrigin[3], Float:bOrigin[3], Float:Vector[3]
	new eBall[2]
	if (!is_user_alive(PlayerSelect) || !pev_valid(Revenant)) return
	pev(Revenant, pev_origin, bOrigin)
	pev(PlayerSelect, pev_origin, pOrigin)
	xs_vec_sub(pOrigin, bOrigin, Vector)
	vector_to_angle(Vector, Vector)
	set_pev(Revenant, pev_angles, Vector)
	for(new i = 0; i <= 1; i++)
	{
		eBall[i] = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "info_target"))
		engfunc(EngFunc_SetModel, eBall[i], Resource[0])
		engfunc(EngFunc_SetSize, eBall[i], Float:{ -1.0, -1.0, -1.0}, Float:{1.0,  1.0,  1.0 })
		set_pev(eBall[i], pev_effects, pev(eBall[i], pev_effects) | EF_NODRAW)
		set_pev(eBall[i], pev_solid, SOLID_BBOX)
		set_pev(eBall[i], pev_movetype, MOVETYPE_FLY)
		set_pev(eBall[i], pev_nextthink, get_gametime() + 0.1)
		pev(Revenant, pev_angles, Angle)
		set_pev(eBall[i], pev_angles, Angle)
	}
	//PlayerSelect = GetRandomAlive(random_num(1, GetAliveCount()))
	get_position(Revenant, 30.0, 50.0, 120.0, Origin)
	engfunc(EngFunc_SetOrigin, eBall[0], Origin)
	get_position(Revenant, 30.0, -20.0, 120.0, Origin)
	engfunc(EngFunc_SetOrigin, eBall[1], Origin)
	set_pev(eBall[0], pev_classname, "eBall_left")	
	set_pev(eBall[1], pev_classname, "eBall_right")
	set_pev(Revenant, pev_movetype, MOVETYPE_NONE)
	Anim(Revenant, fireball)
}

public Ball_Think_Left(ent)
{
	static num, sprite, Float:Origin[3], Float:sOrigin[3]
	if(pev_valid(sprite) && pev_valid(ent))
	{
		pev(ent, pev_origin, sOrigin)
		sOrigin[2] += 50.0
		set_pev(sprite, pev_origin, sOrigin)
	}
	switch(num)
	{
		case 0:
		{
			num++
			set_pev(ent, pev_nextthink, get_gametime() + 1.0)
			return
		}
		case 1:
		{
			num++
			set_pev(ent, pev_nextthink, get_gametime() + 0.4)
			sprite = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "env_sprite"))
			engfunc(EngFunc_SetModel, sprite, Resource[1])
			entity_set_int(sprite, EV_INT_rendermode, 5)
			entity_set_float(sprite, EV_FL_renderamt, 255.0)
			entity_set_float(sprite, EV_FL_scale, 0.5)
			entity_set_int(sprite, EV_INT_movetype, MOVETYPE_FOLLOW)
			set_pev(sprite, pev_framerate, 7.0)
			set_pev(ent, pev_effects, pev(ent, pev_effects) & ~EF_NODRAW) 
			pev(ent, pev_origin, sOrigin)
			sOrigin[2] += 50.0
			set_pev(sprite, pev_origin, sOrigin)
			dllfunc(DLLFunc_Spawn, sprite)
			return
		}
		case 2..5:
		{
			num++
			get_position(ent, -2.0, 5.0, 6.0, Origin)
			set_pev(ent, pev_origin, Origin)
			set_pev(ent, pev_nextthink, get_gametime() + 0.1)
			return
		}
		case 6:
		{
			num++
			set_pev(ent, pev_nextthink, get_gametime() + 0.4)
			return
		}
	}
	engfunc(EngFunc_RemoveEntity, sprite)
	target_ball_ent(ent)
	num = 0
}

public Ball_Think_Right(ent)
{
	static num, sprite, Float:Origin[3], Float:sOrigin[3]
	if(pev_valid(sprite) && pev_valid(ent))
	{
		pev(ent, pev_origin, sOrigin)
		sOrigin[2] += 50.0
		set_pev(sprite, pev_origin, sOrigin)
	}
	switch(num)
	{
		case 0:
		{
			num++
			set_pev(ent, pev_nextthink, get_gametime() + 1.0)
			return
		}
		case 1:
		{
			num++
			set_pev(ent, pev_nextthink, get_gametime() + 0.4)
			sprite = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "env_sprite"))
			engfunc(EngFunc_SetModel, sprite, Resource[1])
			entity_set_int(sprite, EV_INT_rendermode, 5)
			entity_set_float(sprite, EV_FL_renderamt, 255.0)
			entity_set_float(sprite, EV_FL_scale, 0.5)
			entity_set_int(sprite, EV_INT_movetype, MOVETYPE_FOLLOW)
			set_pev(sprite, pev_framerate, 5.0)
			set_pev(ent, pev_effects, pev(ent, pev_effects) & ~EF_NODRAW) 
			pev(ent, pev_origin, sOrigin)
			sOrigin[2] += 50.0
			set_pev(sprite, pev_origin, sOrigin)
			dllfunc(DLLFunc_Spawn, sprite)
			return
		}
		case 2..5:
		{
			num++
			get_position(ent, -2.0, -10.0, 10.0, Origin)
			set_pev(ent, pev_origin, Origin)
			set_pev(ent, pev_nextthink, get_gametime() + 0.1)
			return
		}
	}
	engfunc(EngFunc_RemoveEntity, sprite)
	target_ball_ent(ent)
	num = 0
}

public Ball_Touch(ent, worldent)
{
	if(!pev_valid(ent)) return
	static Float:Origin[3]
	pev(ent, pev_origin, Origin)
	RSound(ent, 2)
	expl(Origin, 0, {253, 233, 16})
	engfunc(EngFunc_RemoveEntity, ent)
}
	

target_ball_ent(ent)
{
	trail(ent, 1)
	static Float:Origin[3], Float:Origin2[3], Float:Vector[3]
	pev(ent, pev_origin, Origin)
	pev(PlayerSelect, pev_origin, Origin2)
	xs_vec_sub(Origin2, Origin, Vector)
	xs_vec_normalize(Vector, Vector)
	xs_vec_mul_scalar(Vector, 2000.0, Vector)
	set_pev(ent, pev_velocity, Vector)
	set_pev(Revenant, pev_movetype, MOVETYPE_PUSHSTEP)
}

public R_TakeDamage(victim, inflictor, attacker, Float:damage, damagetype)
{
	static ClassNameId[32]
	pev(victim, pev_classname, ClassNameId, 31)
	if(equal(ClassNameId, "RevenantBoss"))
	{
		pev(victim, pev_health, g_health)
	}
	return HAM_IGNORED
}

public R_TraceAttack(victim, attacker, Float:damage, Float:direction[3], tracehandle, damage_type)
{
	static Float:End[3], pClassName[32]
	pev(victim, pev_classname, pClassName, 31)
	if(equal(pClassName, "RevenantBoss"))
	{
		if(0 < attacker <= get_maxplayers())
		{
			get_tr2(tracehandle, TR_vecEndPos, End)
			Blood(true, End)
		}
	}
	return HAM_IGNORED
}

public Hook_Killed(victim, attacker, corpse, Float:damage, damagetype) {	
    if (pev(Revenant, pev_deadflag) == DEAD_DYING) {
		{		
			Anim(victim, death)
			RSound(victim, 9)
			set_pev(victim, pev_movetype, MOVETYPE_FLY)
			set_pev(victim, pev_solid, SOLID_NOT)
			set_pev(victim, pev_takedamage, DAMAGE_NO)
			set_pev(victim, pev_deadflag, DEAD_DYING)
			set_pev(victim, pev_velocity, {0.0, 0.0, 0.0})
		}
	}
	return HAM_SUPERCEDE
}

public plugin_precache()
{

	if (zl_boss_map() != 4)
	return
		
	precache_model(RevenantMdl)
	for (new i = 0; i <= charsmax(Resource); i++) 
		g_Resource[i] = precache_model(Resource[i])
		
	for(new i = 0; i <= charsmax(SoundList); i++)
		precache_sound(SoundList[i])
}

public plugin_cfg()
	config_load()
	
public config_load() {	

    if (zl_boss_map() != 4)
	return
		
	new path[64]
	get_localinfo("amxx_configsdir", path, charsmax(path))
	format(path, charsmax(path), "%s/zl/zl_revenantboss.ini", path)
    
	if (!file_exists(path)) {
		new error[100]
		formatex(error, charsmax(error), "Cannot load customization file %s!", path)
		set_fail_state(error)
		return
	}
    
	new linedata[2048], key[64], value[960], section
	new file = fopen(path, "rt")
    
	while (file && !feof(file)) {
		fgets(file, linedata, charsmax(linedata))
		replace(linedata, charsmax(linedata), "^n", "")
       
		if (!linedata[0] || linedata[0] == '/') continue;
		if (linedata[0] == '[') { section++; continue; }
       
		strtok(linedata, key, charsmax(key), value, charsmax(value), '=')
		trim(key)
		trim(value)
		
		switch (section) { 
			case 1: { // GENERAL
				if (equal(key, "BOSS_HEALTH"))
            		cvar_hp_boss = str_to_num(value)
				else if (equal(key, "BOSS_SPEED"))
					cvar_speed = str_to_num(value)	
				else if (equal(key, "BOSS_DAMAGE_EXP"))
					cvar_dmg_expl = str_to_num(value)
				else if (equal(key, "BOSS_DAMAGE_DASH"))
					cvar_dmg_dash = str_to_num(value)
				else if (equal(key, "BOSS_DAMAGE_TURRET"))
					cvar_dmg_turret = str_to_num(value)
				else if (equal(key, "BOSS_TIME_NEXT_ABILITY"))
					cvar_tability = str_to_num(value)
			}
		}
	}
	if (file) fclose(file)
}

public Map_Event()
{
	g_pipe[0] = engfunc(EngFunc_FindEntityByString, g_pipe[0], "targetname", "boss_pipe1")
	g_pipe[1] = engfunc(EngFunc_FindEntityByString, g_pipe[1], "targetname", "boss_pipe2")
	g_pipe[2] = engfunc(EngFunc_FindEntityByString, g_pipe[2], "targetname", "boss_pipe3")
	g_pipe[3] = engfunc(EngFunc_FindEntityByString, g_pipe[3], "targetname", "boss_pipe4")
	g_button[0] = engfunc(EngFunc_FindEntityByString, g_button[0], "targetname", "boss_button1")
	g_button[1] = engfunc(EngFunc_FindEntityByString, g_button[1], "targetname", "boss_button2")
	g_button[2] = engfunc(EngFunc_FindEntityByString, g_button[2], "targetname", "boss_button3")
	g_button[3] = engfunc(EngFunc_FindEntityByString, g_button[3], "targetname", "boss_button4")
	Revenant = engfunc(EngFunc_FindEntityByString, Revenant, "targetname", "boss_spawn")
}

stock MakeEffects(){
    for(new i = 0; i <= get_maxplayers(); i++)
	{
		if(is_user_connected(i))
		{
			message_begin(MSG_ONE, get_user_msgid("ScreenFade"), _, i)
			write_short((8<<12)) // duration
			write_short(0) // hold time
			write_short(0x0000) // fade type
			write_byte(255) // red
			write_byte(40) // green
			write_byte(0) // blue
			write_byte(255) // alpha
			message_end()
		}
		{
		message_begin(MSG_BROADCAST, get_user_msgid("ScreenShake"))
		write_short((1<<12)*4) // amplitude
		write_short((1<<12)*2) // duration
		write_short((1<<12)*10) // frequency
		message_end()
	    }
	}
}

public AP_Button(ent, idcaller, idactivator, use_type, Float:value)
{
	if(ent == g_button[0]) g_pipe_bool[0] = false
	if(ent == g_button[1]) g_pipe_bool[1] = false
	if(ent == g_button[2]) g_pipe_bool[2] = false
	if(ent == g_button[3]) g_pipe_bool[3] = false
}

GetRandomAlive(target_index)
{
	new iAlive
	for(new id = 1; id <= get_maxplayers(); id++)
	{
		if (is_user_alive(id))
			iAlive++
		
		if (iAlive == target_index)
			return id;
	}
	return -1;
}

GetAliveCount()
{
	new iAlive
	for(new id = 1; id <= get_maxplayers(); id++)
	{
		if (is_user_alive(id))
			iAlive++
	}
	return iAlive;
}
	
stock Anim(ent, sequence)
{	
	if(!pev_valid(ent)) return
	
	set_pev(ent, pev_sequence, sequence)
	set_pev(ent, pev_animtime, halflife_time())
	set_pev(ent, pev_framerate, 1.0)
}

stock get_position(id,Float:forw, Float:right, Float:up, Float:vStart[])
{
	new Float:vOrigin[3], Float:vAngle[3], Float:vForward[3], Float:vRight[3], Float:vUp[3]
    
	pev(id, pev_origin, vOrigin)
	pev(id, pev_view_ofs,vUp) //for player
	xs_vec_add(vOrigin,vUp,vOrigin)
	pev(id, pev_angles, vAngle) // if normal entity ,use pev_angles
    
	angle_vector(vAngle,ANGLEVECTOR_FORWARD,vForward) //or use EngFunc_AngleVectors
	angle_vector(vAngle,ANGLEVECTOR_RIGHT,vRight)
	angle_vector(vAngle,ANGLEVECTOR_UP,vUp)
    
	vStart[0] = vOrigin[0] + vForward[0] * forw + vRight[0] * right + vUp[0] * up
	vStart[1] = vOrigin[1] + vForward[1] * forw + vRight[1] * right + vUp[1] * up
	vStart[2] = vOrigin[2] + vForward[2] * forw + vRight[2] * right + vUp[2] * up
}

stock trail(ent, Life)
{
	if(!pev_valid(ent)) return
	
	message_begin(MSG_BROADCAST, SVC_TEMPENTITY)
	write_byte(22)
	write_short(ent)
	write_short(g_Resource[1])
	write_byte(Life)
	write_byte(20)
	write_byte(255)
	write_byte(255)
	write_byte(255)
	write_byte(255)
	message_end()
}

stock expl(Float:Origin[3], scale, Colors[3])
{
	static victim = -1
	message_begin(MSG_BROADCAST,SVC_TEMPENTITY)
	write_byte(TE_EXPLOSION)
	engfunc(EngFunc_WriteCoord, Origin[0])  
	engfunc(EngFunc_WriteCoord, Origin[1])
	engfunc(EngFunc_WriteCoord, Origin[2])
	write_short(g_Resource[3])
	write_byte(scale ? 14 : 40 /* rbbuy "7"*/)
	write_byte(20)
	write_byte(0)
	message_end()
	while((victim = engfunc(EngFunc_FindEntityInSphere, victim, Origin, 200.0)) != 0)
	{
		if(0 < victim <= get_maxplayers() && is_user_alive(victim))
		{
			ExecuteHamB(Ham_TakeDamage, victim, 0, victim, float(cvar_dmg_expl), DMG_SONIC)
			ScreenShake(victim, ((1<<12) * 8), ((2<<12) * 7))
			ScreenFade(victim, 6, 255, 0, 0, 90)
			message_begin(MSG_ONE_UNRELIABLE, get_user_msgid("Damage"), {0,0,0}, victim)
			write_byte(0)
			write_byte(100)
			write_long((1<<1))
			engfunc(EngFunc_WriteCoord, Origin[0])
			engfunc(EngFunc_WriteCoord, Origin[1])
			engfunc(EngFunc_WriteCoord, Origin[2])
			message_end()
			message_begin(MSG_ONE_UNRELIABLE, get_user_msgid("Damage"), {0,0,0}, victim)
			write_byte(0)
			write_byte(1)
			write_long(8)
			write_coord(0)
			write_coord(0)
			write_coord(0)
			message_end()
		}
	}
	Color(Origin, 15, 10, Colors)
}

stock ScreenShake(id, duration, frequency)
{
	if(!is_user_alive(id)) return
	
	message_begin(MSG_ONE_UNRELIABLE, get_user_msgid("ScreenShake"), _, id);
	write_short(1<<14)
	write_short(duration)
	write_short(frequency)
	message_end();
}

stock ScreenFade(id, Timer, Colors1, Colors2, Colors3, Alpha)
{
	if(!is_user_connected(id)) return
	
	message_begin(MSG_ONE_UNRELIABLE, get_user_msgid("ScreenFade"), _, id);
	write_short((1<<12) * Timer)
	write_short(1<<12)
	write_short(0)
	write_byte(Colors1)
	write_byte(Colors2)
	write_byte(Colors3)
	write_byte(Alpha)
	message_end()
}

stock Color(Float:ROrig[3], Rad, Time, Colors[3])
{		
	engfunc(EngFunc_MessageBegin, MSG_PAS, SVC_TEMPENTITY, ROrig, 0)
	write_byte(TE_DLIGHT) // TE id
	engfunc(EngFunc_WriteCoord, ROrig[0]) // x
	engfunc(EngFunc_WriteCoord, ROrig[1]) // y
	engfunc(EngFunc_WriteCoord, ROrig[2]) // z
	write_byte(Rad) // radius
	write_byte(Colors[0]) // r
	write_byte(Colors[1]) // g
	write_byte(Colors[2]) // b
	write_byte(Time*10) //life
	write_byte(100) //decay rate
	message_end()
}

stock oxigen_ap(Float:origin[3], Float:velocity[3])
{
	message_begin(MSG_BROADCAST, SVC_TEMPENTITY)
	write_byte(120)
	engfunc(EngFunc_WriteCoord, origin[0]) // x
	engfunc(EngFunc_WriteCoord, origin[1]) // y
	engfunc(EngFunc_WriteCoord, origin[2]) // z
	engfunc(EngFunc_WriteCoord, velocity[0]) // x
	engfunc(EngFunc_WriteCoord, velocity[1]) // y
	engfunc(EngFunc_WriteCoord, velocity[2]) // z
	write_short(g_Resource[5])
	write_byte(10)
	write_byte(1)
	write_byte(0)
	write_byte(5)
	message_end()
}

stock PlayerHp(hp) {
	new Count, Hp
	for(new id = 1; id <= get_maxplayers(); id++)
		if (is_user_connected(id) && !is_user_bot(id))
			Count++
			
	Hp = hp * Count
	return Hp
}

stock Blood(bool:What, Float:Orig[3]) 
{	
	message_begin(MSG_BROADCAST, SVC_TEMPENTITY);
	write_byte(TE_BLOODSPRITE);
	engfunc(EngFunc_WriteCoord, Orig[0])
	engfunc(EngFunc_WriteCoord, Orig[1])
	engfunc(EngFunc_WriteCoord, Orig[2])
	write_short(g_Resource[7])
	write_short(g_Resource[8])
	write_byte(What ? 184 : 77)
	write_byte(What ? random_num(1, 2) : 6)
	message_end();
}

stock RSound(Ent, Sound) engfunc(EngFunc_EmitSound, Ent, CHAN_AUTO, SoundList[_:Sound], VOL_NORM, ATTN_NORM, 0, PITCH_NORM)
stock Float:fm_get_ent_speed(id){
	if(!pev_valid(id)) return 0.0
	static Float:vVelocity[3]
	pev(id, pev_velocity, vVelocity)
	vVelocity[2] = 0.0
	return vector_length(vVelocity);
} 