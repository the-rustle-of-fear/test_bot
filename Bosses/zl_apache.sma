#include <amxmodx>
#include <engine>
#include <hamsandwich>
#include <fakemeta>
#include <xs>

#define NAME		"[CSO] Apache"
#define VERSION		"1.0"
#define AUTHOR		"Alexander.3"

//Personal setting
//#define BUYMENU
#define ZP43
//#define ZP50

#if defined BUYMENU
#include <buymenu>
#endif
#if defined ZP43
#include <zombieplague>
#endif
#if defined ZP50
#include <zp50_ammopacks>
#endif
//Npc
#define NPC_MISSILE_HP	200
//#define NPC
//#definde DEBUG
static g_Apache
static g_ApacheTarget
static g_ApacheLaser
static g_time
static g_aggressive
static next_trace
static bool:g_wait
static bool:Attack_Pre[4]
static Float:dmg_buffer[33]
static Float:frag_buffer[33]

static Float:g_health
static Float:timer_sec
static Float:timer_hp
static Float:timer_air
static Float:timer_laser
static Float:timer_bullet
static Float:timer_smoke
static Float:timer_sound_idle
static bool:apache_crash
static bool:apache_laser
static bool:apache_destroy
static bool:apache_finalexpl
static Float:Apache_Trace[3]
static State
enum _:
{
	FALSE = 0,
	MISSILE,
	BULLET
}
static const ApacheMdl[] = "models/npc/apache/apache.mdl"
static const ApacheMissileMdl[] = "models/npc/apache/missile.mdl"
static HudTxt[51] = "__________________________________________________"
static const ClassName[] = "ApacheBoss"
static const ClassMissile[] = "ApacheMissile"
#if defined NPC
static const NPC_MissileMdl[] = "models/npc/apache/npc_missile.mdl"
static const ClassNpcMissile[] = "NPC_Missile"
#endif
static const Sprite[][] = 
{
	"sprites/laserbeam.spr",	// 0
	"sprites/eexplo.spr",		// 1
	"sprites/wall_puff1.spr",	// 2
	"sprites/black_smoke3.spr",	// 3
	"models/gibs_stairsmetal.mdl",	// 4
	"sprites/blood.spr",		// 5
	"sprites/bloodspray.spr",	// 6
	"models/woodgibs.mdl"		// 7
	
}
static g_Sprite[sizeof Sprite]
static const SoundList[][] =
{
	"npc/zombie_scenario_ready.mp3",	// 0
	"npc/scenario_rush.mp3",		// 1
	"npc/apache/crash.wav",			// 2
	"npc/apache/drop.wav",			// 3
	"npc/apache/fire.wav",			// 4
	"npc/apache/idle.wav",			// 5
	"npc/apache/rocket_exp.wav",		// 6
	"npc/apache/rocket_lauch.wav",		// 7
	"weapons/awp1.wav"			// 8
}
static cvar_apache_hp
static cvar_human_hp
static cvar_speed
static cvar_shootdamage_min
static cvar_shootdamage_max
static cvar_missiledamage_min
static cvar_missiledamage_max
static cvar_prepare_time
static cvar_nextmap
static cvar_spark
static cvar_dmg
static cvar_reward
static cvar_true_reward
static cvar_frag_dmg
static cvar_frag_reward

static HP_HUMAN
static HP
static SPEED
static SHOOT_DAMAGE
static DMG_MISSILE
static PREPARE_TIME
static MAP_NEXT[20]
static SPARK
static MONEY_DMG
static MONEY_REWARD
static FRAG_DMG
static FRAG_REWARD
public plugin_init()
{
	register_plugin(NAME, VERSION, AUTHOR)
	
	register_logevent("Apache_Start", 2, "1=Round_Start")
	register_logevent("changemap2", 2, "1=Round_End")
	register_forward(FM_Think, "Apache_HpBar")
	register_think(ClassName, "Apache_Think")
	register_touch(ClassMissile, "*", "Apache_MissileTouch")
	RegisterHam(Ham_TakeDamage, "info_target", "Apache_TakeDamage", 0)
	RegisterHam(Ham_TraceAttack, "info_target", "Apache_TraceAttack", 0)
	RegisterHam(Ham_Spawn, "player", "PlayerSpawn", 1)
	
	cvar_apache_hp 		= register_cvar("npc_apache_hp", "150000")
	cvar_speed		= register_cvar("npc_apache_speed", "150")
	cvar_human_hp		= register_cvar("npc_apache_human_hp", "700")
	cvar_shootdamage_min	= register_cvar("npc_apache_shootdamage_min", "50")
	cvar_shootdamage_max	= register_cvar("npc_apache_shootdamage_max", "100")
	cvar_missiledamage_min	= register_cvar("npc_apache_missiledamage_min", "100")
	cvar_missiledamage_max	= register_cvar("npc_apache_missiledamage_max", "200")
	cvar_prepare_time	= register_cvar("npc_apache_prepare", "120")
	cvar_nextmap		= register_cvar("npc_apache_nextmap", "hs_hellfire_boss")
	cvar_spark		= register_cvar("npc_apache_spark", "100")
	cvar_true_reward	= register_cvar("npc_apache_reward", "0")
	cvar_dmg		= register_cvar("npc_apache_money_dmg", "1000")
	cvar_reward		= register_cvar("npc_apache_money_reward", "500")
	cvar_frag_dmg		= register_cvar("npc_apache_frag_dmg", "1000")
	cvar_frag_reward	= register_cvar("npc_apache_frag_reward", "1")
	
	HP 		= get_pcvar_num(cvar_apache_hp)
	SPEED		= get_pcvar_num(cvar_speed)
	HP_HUMAN	= get_pcvar_num(cvar_human_hp)
	SHOOT_DAMAGE	= random_num(get_pcvar_num(cvar_shootdamage_min), get_pcvar_num(cvar_shootdamage_max))
	DMG_MISSILE	= random_num(get_pcvar_num(cvar_missiledamage_min), get_pcvar_num(cvar_missiledamage_max))
	PREPARE_TIME	= get_pcvar_num(cvar_prepare_time)
	SPARK		= get_pcvar_num(cvar_spark)
	MONEY_DMG	= get_pcvar_num(cvar_dmg)
	MONEY_REWARD	= get_pcvar_num(cvar_reward)
	FRAG_DMG	= get_pcvar_num(cvar_frag_dmg)
	FRAG_REWARD	= get_pcvar_num(cvar_frag_reward)
	get_pcvar_string(cvar_nextmap, MAP_NEXT, charsmax(MAP_NEXT))
	
	new MapName[64]
	get_mapname(MapName, 63)
	if(contain(MapName, "hs_hellfire_boss" ) == -1)
	{
		server_cmd("sv_allowdownload 1")
		pause("ad")
	}
	else
		server_cmd("sv_allowdownload 0")
	
	#if defined NPC
	register_clcmd("say /test", "test_npc")
	#endif
	#if defined DEBUG
	register_clcmd("say /noclip", "noclip")
	register_clcmd("say /origin", "origin")
	#endif
}

#if defined DEBUG
public noclip(id) set_user_noclip(id, !get_user_noclip(id))
public origin(id)
{
	new Float: origin[3]
	entity_get_vector(id, EV_VEC_origin, origin);
	client_print(id,print_console,"{%f,%f,%f} ",origin[0],origin[1],origin[2]);
}
#endif

public PlayerSpawn(id)
{	
	if(!Attack_Pre[0])
	{
		if(!is_user_alive(id)) return
		#if defined BUYMENU
		zp_cs_set_user_money(id, zp_cs_get_user_money(id) + 1000)
		#endif
		set_pev(id, pev_health, float(HP_HUMAN))
		client_cmd(id, "mp3 play ^"sound/%s^"", SoundList[0])
		
		message_begin(MSG_ONE_UNRELIABLE, get_user_msgid("HideWeapon"), _, id)
		write_byte(16)
		message_end()
	}
	else
	{
		client_cmd(id, "mp3 play ^"sound/%s^"", SoundList[1])
		#if defined ZP50
		server_cmd("zp_respawn_on_suicide 1")
		#else
		server_cmd("zp_respawn_on_worldspawn_kill 0")
		#endif
		server_cmd("zp_deathmatch 0")
		user_kill(id)
	}
}

public Apache_Think(Ent)
{
	static Float:timer_missile
	if(pev(Ent, pev_deadflag) == DEAD_DYING) return
	
	if(apache_destroy)
	{
		static Float:Origin[3]
		pev(Ent, pev_origin, Origin)
		if(pev(Ent, pev_flags) & FL_ONGROUND)
		{
			set_pev(Ent, pev_deadflag, DEAD_DYING)
			set_pev(Ent, pev_velocity, Float:{0.0, 0.0, 0.0})
			set_pev(Ent, pev_avelocity, Float:{0.0, 0.0, 0.0})
			apache_finalexpl = true
			expl(Origin)
			Wreck(Origin, {0.0, 0.0, 10.0}, 20.0, {160.0, 160.0, 160.0}, 30, 100, 50, (0x02), g_Sprite[4])
			set_task(12.0, "changemap")
			ApacheSound(Ent, 2)
			engfunc(EngFunc_RemoveEntity, Ent)
			return
		}
		
		set_pev(Ent, pev_velocity, Float:{0.0, 0.0, -300.0})
		set_pev(Ent, pev_avelocity, Float:{0.0, 500.0, 0.0})
		set_pev(Ent, pev_nextthink, get_gametime() + 0.1)
		expl(Origin)
		if(!apache_crash)
		{
			ApacheSound(Ent, 3)
			apache_crash = true
		}
		return
	}
	
	if(Attack_Pre[0])
	{
		if(timer_sound_idle <= get_gametime())
		{
			ApacheSound(Ent, 5)
			timer_sound_idle = get_gametime() + 2.0
		}
		if(timer_air <= get_gametime())
		{
			new Float: Apache_Origin[3], Float:Apache_Vector[3], Float:Apache_Len
			pev(Ent, pev_origin, Apache_Origin)
			xs_vec_sub(Apache_Trace, Apache_Origin, Apache_Vector)
			Apache_Len = xs_vec_len(Apache_Vector)
			new Float:num = floatsqroot(float(SPEED)*float(SPEED) / (Apache_Vector[0]*Apache_Vector[0] + Apache_Vector[1]*Apache_Vector[1] + Apache_Vector[2]*Apache_Vector[2]))
			Apache_Vector[0] *= num
			Apache_Vector[1] *= num
			Apache_Vector[2] *= num
			set_pev(Ent, pev_velocity, Apache_Vector)
			
			if(Apache_Len <= 250)
			{
				State = FALSE
				g_ApacheLaser = GetRandomAliveLaser(random_num(1, GetAliveCountLaser()))
				g_ApacheTarget = GetRandomAlive(random_num(1, GetAliveCount()))
				timer_laser = get_gametime() + 4.0
				apache_laser = true
				switch(random_num(1, 2))
				{
					case 1: { State = MISSILE; timer_missile = get_gametime() + 5.0; }
					case 2: { State = BULLET; timer_bullet = get_gametime() + 5.0; }
				}
				switch(next_trace)
				{
					case 0: { Apache_Trace = Float:{1175.906616, -873.638122, 752.288452}; next_trace++; }
					case 1: { Apache_Trace = Float:{1184.380493, 977.721435, 1020.494934}; next_trace++; }
					case 2: { Apache_Trace = Float:{-629.296508, 913.598144, 609.033325}; next_trace++; }
					case 3: { Apache_Trace = Float:{-590.745971, -294.741760, 492.874664}; next_trace = 0; }
				}
				Attack_Pre[1] = true
			}
			avelocity(Ent)
			timer_air = get_gametime() + 0.1
		}	
	}
	switch(State)
	{
		case FALSE: {}
		case MISSILE:
		{
			if(timer_missile <= get_gametime())
			{
				Apache_Missile()
				timer_missile = get_gametime() + 0.1
			}
		}
		case BULLET:
		{
			if(timer_bullet <= get_gametime())
				Apache_Bullet()
		}
	}
	if(apache_laser)
	{
		Apache_Laser()
		if(timer_laser <= get_gametime())
		{
			if(is_user_alive(g_ApacheLaser) && fm_entity_see(g_Apache, g_ApacheLaser))
				ExecuteHamB(Ham_Killed, g_ApacheLaser, g_ApacheLaser, 2)
				
			ApacheSound(Ent, 8)
			apache_laser = false
		}
	}
	set_pev(Ent, pev_nextthink, get_gametime() + 0.1)
}

public Apache_Missile()
{
	if(!pev_valid(g_Apache)) return
	if(!is_user_alive(g_ApacheTarget)) 
	{
		g_ApacheTarget = GetRandomAlive(random_num(1, GetAliveCount()))
		return
	}
	new ApacheMissile = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "info_target"))
	static Float:StartOrigin[3], Float:Velocity[3], sw, Float:Origin[3]
	ApacheSound(g_Apache, 7)
	pev(g_Apache, pev_origin, StartOrigin)
	set_pev(ApacheMissile, pev_classname, ClassMissile)
	engfunc(EngFunc_SetModel, ApacheMissile, ApacheMissileMdl)
	set_pev(ApacheMissile, pev_mins, {-1.0, -1.0, -1.0})
	set_pev(ApacheMissile, pev_maxs, {1.0, 1.0, 1.0})
	switch(sw)
	{
		case 0:
		{
			StartOrigin[0] += 50.0
			StartOrigin[1] += 50.0
			sw++
		}
		case 1:
		{
			StartOrigin[0] -= 50.0
			StartOrigin[1] -= 50.0
			sw = 0
		}
	}
	StartOrigin[2] += 25.0
	engfunc(EngFunc_SetOrigin, ApacheMissile, StartOrigin)
	set_pev(ApacheMissile, pev_solid, 2)
	set_pev(ApacheMissile, pev_movetype, 5)
	pev(g_ApacheTarget, pev_origin, Origin)
	xs_vec_sub(Origin, StartOrigin, Velocity)
	set_pev(ApacheMissile, pev_velocity, Velocity)
	vector_to_angle(Velocity, Velocity)
	set_pev(ApacheMissile, pev_angles, Velocity)
	
	message_begin(MSG_BROADCAST, SVC_TEMPENTITY)
	write_byte(22)
	write_short(ApacheMissile)
	write_short(g_Sprite[0])
	write_byte(10)
	write_byte(3)
	write_byte(255)
	write_byte(255)
	write_byte(255)
	write_byte(255)
	message_end()
}

public Apache_Bullet()
{
	static Float:Origin[3], Float:Origin2[3], Float:StartOrigin[3], tr, Target
	new Float:Angle[3]
	static const decals[] = {41, 42, 43, 44, 45} 
	if(!pev_valid(g_Apache) || !is_user_alive(g_ApacheTarget)) return
	new ApacheBullet = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "info_target"))
	pev(g_ApacheTarget, pev_origin, Origin)
	pev(g_Apache, pev_origin, StartOrigin)
	xs_vec_sub(Origin, StartOrigin, Angle)
	vector_to_angle(Angle, Angle)
	
	static Float:Controller
	Controller = (Angle[0] * 255.0 / 360.0) - 10.0
	set_pev(g_Apache, pev_controller_1, floatround(Controller, floatround_ceil))

	engfunc(EngFunc_TraceLine, StartOrigin, Origin, DONT_IGNORE_MONSTERS, -1, tr)
	get_tr2(tr, TR_vecEndPos, Origin2)
	Target = get_tr2(tr, TR_pHit)
	
	if(pev_valid(Target))
	{
		static szClassName[32]
		pev(Target, pev_classname, szClassName, charsmax(szClassName))
		if(equali(szClassName, "func_breakable"))
		{
			Wreck(Origin, {0.0, 0.0, 10.0}, 20.0, {160.0, 160.0, 160.0}, 30, 100, 50, (0x02), g_Sprite[7])
			engfunc(EngFunc_RemoveEntity, Target)
		}
	}
	
	if(is_user_alive(Target))
	{
		static Float:Origin[3]
		pev(Target, pev_origin, Origin)
		
		message_begin(MSG_BROADCAST, SVC_TEMPENTITY) 
		write_byte(TE_BLOODSPRITE)
		engfunc(EngFunc_WriteCoord, Origin[0])  
		engfunc(EngFunc_WriteCoord, Origin[1])  
		engfunc(EngFunc_WriteCoord, Origin[2]) 
		write_short(g_Sprite[5])
		write_short(g_Sprite[6])
		write_byte(77)
		write_byte(random_num(1,3))
		message_end()
		message_begin(MSG_ONE_UNRELIABLE, get_user_msgid("Damage"), {0,0,0}, Target)
		write_byte(0)
		write_byte(100)
		write_long((1<<1))
		engfunc(EngFunc_WriteCoord, Origin[0])
		engfunc(EngFunc_WriteCoord, Origin[1])
		engfunc(EngFunc_WriteCoord, Origin[2])
		message_end()
		ExecuteHamB(Ham_TakeDamage, Target, 0, Target, float(SHOOT_DAMAGE), DMG_BULLET)
	}
	
	message_begin(MSG_BROADCAST, SVC_TEMPENTITY)
	write_byte(TE_TRACER)
	engfunc(EngFunc_WriteCoord, StartOrigin[0])  
	engfunc(EngFunc_WriteCoord, StartOrigin[1])  
	engfunc(EngFunc_WriteCoord, StartOrigin[2])  
	engfunc(EngFunc_WriteCoord, Origin2[0])  
	engfunc(EngFunc_WriteCoord, Origin2[1])  
	engfunc(EngFunc_WriteCoord, Origin2[2]) 
	message_end()
	
	message_begin(MSG_BROADCAST, SVC_TEMPENTITY)
	write_byte(TE_GUNSHOTDECAL)
	engfunc(EngFunc_WriteCoord, Origin2[0])  
	engfunc(EngFunc_WriteCoord, Origin2[1])  
	engfunc(EngFunc_WriteCoord, Origin2[2]) 
	write_short(ApacheBullet)
	write_byte(decals[random(charsmax(decals))])
	message_end()
	ApacheSound(g_Apache, 4)
	engfunc(EngFunc_RemoveEntity, ApacheBullet)
}

public Apache_Laser()
{
	static Float:Origin[3], Float:Origin2[3], Float:Origin3[3], tr
	if(!pev_valid(g_Apache) || !is_user_alive(g_ApacheLaser)) return
	pev(g_Apache, pev_origin, Origin)
	pev(g_ApacheLaser, pev_origin, Origin3)
	engfunc(EngFunc_TraceLine, Origin, Origin3, DONT_IGNORE_MONSTERS, -1, tr)
	get_tr2(tr, TR_vecEndPos, Origin2)
	message_begin(MSG_BROADCAST, SVC_TEMPENTITY)
	write_byte(fm_entity_see(g_Apache, g_ApacheLaser) ? TE_BEAMENTS : TE_BEAMENTPOINT)
	write_short(g_Apache)
	if(fm_entity_see(g_Apache, g_ApacheLaser))
		write_short(g_ApacheLaser)
	else
	{
		engfunc(EngFunc_WriteCoord, Origin2[0])  
		engfunc(EngFunc_WriteCoord, Origin2[1]) 
		engfunc(EngFunc_WriteCoord, Origin2[2]) 
	}
	write_short(g_Sprite[0])
	write_byte(1)
	write_byte(1)
	write_byte(1)
	write_byte(10)
	write_byte(0)
	write_byte(255)
	write_byte(0)
	write_byte(0)
	write_byte(60)
	write_byte(0)
	message_end() 
}

public Apache_MissileTouch(Ent, WorldEnt)
{
	if(!pev_valid(Ent)) return
	static Float:Origin[3]
	static Float:Origin2[3]
	static const decal[] = { 46, 47, 48 }
	static victim = -1
	static szClassname[32]
	pev(Ent, pev_origin, Origin)
	message_begin(MSG_BROADCAST, SVC_TEMPENTITY)
	write_byte(TE_WORLDDECAL)
	engfunc(EngFunc_WriteCoord, Origin[0])  
	engfunc(EngFunc_WriteCoord, Origin[1])  
	engfunc(EngFunc_WriteCoord, Origin[2])  
	write_byte(decal[random_num(0, charsmax(decal))])
	message_end()
	ApacheSound(Ent, 6)
	expl(Origin)
	while((victim = engfunc(EngFunc_FindEntityInSphere, victim, Origin, 200.0)) != 0)
	{
		pev(victim, pev_classname, szClassname, charsmax(szClassname))
		if(0 < victim <= get_maxplayers() && is_user_alive(victim))
		{
			pev(victim, pev_origin, Origin2)
			ExecuteHamB(Ham_TakeDamage, victim, 0, victim, float(DMG_MISSILE), DMG_SONIC)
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
		if(equali(szClassname, "func_breakable"))
		{
			Wreck(Origin2, {0.0, 0.0, 10.0}, 20.0, {160.0, 160.0, 160.0}, 30, 100, 50, (0x02), g_Sprite[7])
			engfunc(EngFunc_RemoveEntity, victim)
		}
	}
	engfunc(EngFunc_RemoveEntity, Ent)
}

#if defined NPC
public test_npc()
{
	new NPC_Missile = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "info_target"))
	/*engfunc(EngFunc_SetModel, NPC_Missile, NPC_MissileMdl)
	engfunc(EngFunc_SetSize, NPC_Missile, Float:{ -15.0, -15.0, -36.0}, Float:{15.0,  15.0,  72.0 })
	engfunc(EngFunc_SetOrigin, NPC_Missile, Float:{-441.951904,-659.766235,-155.968749})
	set_pev(NPC_Missile, pev_classname, ClassNpcMissile)
	set_pev(NPC_Missile, pev_solid, SOLID_BBOX)
	set_pev(NPC_Missile, pev_movetype, MOVETYPE_NONE)
	//set_pev(NPC_Missile, pev_solid, 2)
	//set_pev(NPC_Missile, pev_movetype, 5)
	set_pev(NPC_Missile, pev_deadflag, DEAD_NO)
	set_pev(NPC_Missile, pev_flags, FL_MONSTER)
	set_pev(NPC_Missile, pev_max_health, float(NPC_MISSILE_HP))
	set_pev(NPC_Missile, pev_health, float(NPC_MISSILE_HP))
	set_pev(NPC_Missile, pev_takedamage, DAMAGE_YES)
	set_pev(NPC_Missile, pev_sequence, 4)
	set_pev(NPC_Missile, pev_animtime, halflife_time())
	set_pev(NPC_Missile, pev_framerate, 1.0)*/
	
	client_print(0, print_chat, "1")
	//set_pev(NPC_Missile[NPC_MissileNum], pev_nextthink, get_gametime() + 1.0)
	set_pev(NPC_Missile, pev_classname, ClassNpcMissile)
	engfunc(EngFunc_SetModel, NPC_Missile, NPC_MissileMdl)
	set_pev(NPC_Missile, pev_mins, {-1.0, -1.0, -1.0})
	set_pev(NPC_Missile, pev_maxs, {1.0, 1.0, 1.0})
	engfunc(EngFunc_SetOrigin, NPC_Missile, Float:{-441.951904,-659.766235,-155.968749})
	set_pev(NPC_Missile, pev_solid, 2)
	set_pev(NPC_Missile, pev_movetype, 5)
}
#endif

public plugin_precache()
{
	precache_model(ApacheMdl)
	precache_model(ApacheMissileMdl)
	precache_model("models/hiuboss/tree_palm.mdl")
	precache_model("models/hiuboss/antenna_urban.mdl")
	precache_model("models/gibs_stairsmetal.mdl")
	for (new i = 0; i <= charsmax(Sprite); i++) 
		g_Sprite[i] = precache_model(Sprite[i])
		
	for(new i = 0; i <= charsmax(SoundList); i++)
		precache_sound(SoundList[i])
}

public Apache_Start()
{
	static Float:Origin[3], Float:AimVector[3]
	g_Apache = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "info_target"))
	Apache_Trace = Float:{-590.745971, -294.741760, 492.874664}
	pev(g_ApacheTarget, pev_origin, Origin)
	
	// Apach
	engfunc(EngFunc_SetModel, g_Apache, ApacheMdl)
	engfunc(EngFunc_SetSize, g_Apache, Float:{ -32.0, -32.0, 20.0}, Float:{  32.0,  32.0,  96.0 })
	engfunc(EngFunc_SetOrigin, g_Apache, Float:{-629.296508, 913.598144, 609.033325})
	set_pev(g_Apache, pev_classname, ClassName)	
	set_pev(g_Apache, pev_solid, SOLID_BBOX)
	set_pev(g_Apache, pev_movetype, MOVETYPE_FLY)
	set_pev(g_Apache, pev_takedamage, DAMAGE_NO)
	set_pev(g_Apache, pev_deadflag, DEAD_NO)
	set_pev(g_Apache, pev_flags, FL_MONSTER)
	set_pev(g_Apache, pev_max_health, float(HP))
	set_pev(g_Apache, pev_health, float(HP))
	set_pev(g_Apache, pev_nextthink, get_gametime() + (PREPARE_TIME + 1.0))
	set_pev(g_Apache, pev_sequence, 0)
	set_pev(g_Apache, pev_animtime, halflife_time())
	set_pev(g_Apache, pev_framerate, 1.0)
	set_pev(g_Apache, pev_controller_0, 125)
	set_pev(g_Apache, pev_controller_1, 125)
	set_pev(g_Apache, pev_effects, pev(g_Apache, pev_effects) | EF_NODRAW)
	xs_vec_sub(Origin, Float:{-629.296508, 913.598144, 609.033325}, AimVector)
	vector_to_angle(AimVector, AimVector)
	set_pev(g_Apache, pev_angles, AimVector)
	State = FALSE
	#if defined DEBUG
	g_time = 3
	#else
	g_time = PREPARE_TIME
	#endif
	g_wait = true
}


public Apache_HpBar() 
{
	if(GetAliveCount() == 0) return
	static Float:Procent
	if(g_wait == true)
	{
		if(g_time > 0)
		{
			if(timer_sec <= get_gametime())
			{
				g_time--
				client_print(0, print_center, "%L (%d)", 0, "APACHE_PREPARE", g_time)
				timer_sec = get_gametime() + 1.0
			}
			pev(g_Apache, pev_health, g_health)
			Procent = 100.0
			
		}
		else
		{		
			HudTxt[(50*floatround(g_health)) / floatround(float(HP))] = EOS
			Procent = g_health * 100.0 / float(HP)
			
			if(Procent <= 50)
			{
				if(40 < Procent <= 50)
					g_aggressive = 0
				else
				if(30 < Procent <= 40)
					g_aggressive = 1
				else
				if(20 < Procent <= 30)
					g_aggressive = 2
				else
				if(10 < Procent <= 20)
					g_aggressive = 3
				else
				if(Procent <= 10)
					g_aggressive = 4
				
				Smoke()
			}
			
			if(timer_hp < get_gametime()) // 0.35
			{
				set_dhudmessage(255, 0, 0, 0.27, 0.086, 0, 0.0, 9999.4, 0.0, 0.4) 
				show_dhudmessage(0, "__________________________________________________") 
				set_dhudmessage(255, 0, 0, 0.27, 0.087, 0, 0.0, 9999.4, 0.0, 0.4) 
				show_dhudmessage(0, "__________________________________________________") 
				set_dhudmessage(255, 0, 0, 0.27, 0.088, 0, 0.0, 9999.4, 0.0, 0.4) 
				show_dhudmessage(0, "__________________________________________________") 
				set_dhudmessage(255, 0, 0, 0.27, 0.089, 0, 0.0, 9999.4, 0.0, 0.4) 
				show_dhudmessage(0, "__________________________________________________") 
		
				set_dhudmessage(255, 255, 0, 0.27, 0.086, 0, 0.0, 9999.4, 0.0, 0.4)
				show_dhudmessage(0, HudTxt)
				set_dhudmessage(255, 255, 0, 0.27, 0.087, 0, 0.0, 9999.4, 0.0, 0.4)
				show_dhudmessage(0, HudTxt)
				set_dhudmessage(255, 255, 0, 0.27, 0.088, 0, 0.0, 9999.4, 0.0, 0.4)
				show_dhudmessage(0, HudTxt)
				set_dhudmessage(255, 255, 0, 0.27, 0.089, 0, 0.0, 9999.4, 0.0, 0.4) 
				show_dhudmessage(0, HudTxt)
		
				timer_hp = get_gametime() + 0.2;
			}
			if(!Attack_Pre[0])
			{
				g_ApacheTarget = GetRandomAlive(random_num(1, GetAliveCount()))
				Apache_Attacked_Pre()
				Attack_Pre[0] = true
			}
		}
	}
} 

public Apache_TakeDamage(victim, inflictor, attacker, Float:damage, damagetype)
{
	static ClassNameId[32]	
	pev(victim, pev_classname, ClassNameId, 31)
	if(equal(ClassNameId, ClassName))
	{
		pev(victim, pev_health, g_health)
		if(g_health <= damage)
		{
			set_pev(victim, pev_movetype, MOVETYPE_FLY)
			set_pev(victim, pev_solid, SOLID_NOT)
			set_pev(victim, pev_takedamage, DAMAGE_NO)
			apache_destroy = true
			return HAM_SUPERCEDE
		}
		if(g_health >= damage)
		{
			if(get_pcvar_num(cvar_true_reward))
			{
				dmg_buffer[attacker] += damage
				if(dmg_buffer[attacker] >= float(MONEY_DMG))
				{
					dmg_buffer[attacker] -= float(MONEY_DMG)
					#if defined BUYMENU
					zp_cs_set_user_money(attacker, zp_cs_get_user_money(attacker) + MONEY_REWARD)
					#endif
					#if defined ZP43
					zp_set_user_ammo_packs(attacker, zp_get_user_ammo_packs(attacker) + MONEY_REWARD)
					#endif
					#if defined ZP50
					zp_ammopacks_set(attacker, zp_ammopacks_get(attacker) + MONEY_REWARD)
					#endif
				}
			}
			frag_buffer[attacker] += damage
			if(frag_buffer[attacker] >= float(FRAG_DMG))
			{
				frag_buffer[attacker] -= float(FRAG_DMG)
				set_pev(attacker, pev_frags, pev(attacker, pev_frags) + float(FRAG_REWARD))
				
				message_begin(MSG_BROADCAST, get_user_msgid("ScoreInfo"))
				write_byte(attacker)
				write_short(pev(attacker, pev_frags))
				write_short(get_user_deaths(attacker))
				write_short(0)
				write_short(get_user_team(attacker))
				message_end()
			}
		}
	}
	#if defined NPC
	static NpcHp
	if(equal(ClassNameId, ClassNpcMissile))
	{
		pev(victim, pev_health, NpcHp)
		if(NpcHp <= damage)
		{
			set_pev(victim, pev_movetype, MOVETYPE_FLY)
			set_pev(victim, pev_solid, SOLID_NOT)
			set_pev(victim, pev_takedamage, DAMAGE_NO)
			return HAM_SUPERCEDE
		}
	}
	#endif
		
	return HAM_IGNORED
}

public Apache_TraceAttack(victim, attacker, Float:damage, Float:direction[3], tracehandle, damage_type)
{
	static Float:End[3], pClassName[32]
	
	pev(victim, pev_classname, pClassName, 31)
	
	if(equal(pClassName, ClassName))
	{
		if(0 < attacker <= get_maxplayers())
		{
			get_tr2(tracehandle, TR_vecEndPos, End)
			static dmg 
			dmg = random_num(0, 100)
			
			if(dmg <= SPARK)
			{
				message_begin(MSG_BROADCAST, SVC_TEMPENTITY)
				write_byte(TE_SPARKS)
				engfunc(EngFunc_WriteCoord, End[0])
				engfunc(EngFunc_WriteCoord, End[1])
				engfunc(EngFunc_WriteCoord, End[2])
				message_end()
			
			}
		}
	}
	return HAM_IGNORED
}

public changemap()
	server_cmd("changelevel ^"%s^"", MAP_NEXT)

public changemap2()
	set_task(4.5, "changemap")

Apache_Attacked_Pre()
{
	client_cmd(0, "mp3 play ^"sound/%s^"", SoundList[1])
	set_pev(g_Apache, pev_takedamage, DAMAGE_YES)
	set_pev(g_Apache, pev_effects, pev(g_Apache, pev_effects) & ~EF_NODRAW) 
}

Smoke()
{
	if(!pev_valid(g_Apache)) return
	if(timer_smoke <= get_gametime())
	{
		static Origin[3]
		pev(g_Apache, pev_origin, Origin)
		message_begin(MSG_BROADCAST, SVC_TEMPENTITY)
		if(g_aggressive == 3 || g_aggressive == 4)
			write_byte(TE_SMOKE)
		else
			write_byte(TE_SPRITE)
		engfunc(EngFunc_WriteCoord, Origin[0])
		engfunc(EngFunc_WriteCoord, Origin[1])
		engfunc(EngFunc_WriteCoord, Origin[2])
		if(g_aggressive == 3 || g_aggressive == 4)
			write_short(g_Sprite[3])
		else
			write_short(g_Sprite[2])
		if(g_aggressive != 4)
			write_byte(100)
		else
			write_byte(30)
		if(!g_aggressive)
			write_byte(80)
		else
		if(g_aggressive == 1)
			write_byte(150)
		else
		if(g_aggressive == 2)
			write_byte(255)
		else
		if(g_aggressive == 3)
			write_byte(10)
		else
			write_byte(12)
		message_end()
		timer_smoke = get_gametime() + 2.0
	}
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

GetRandomAliveLaser(target_index)
{
	new iAlive
	
	for(new id = 1; id <= get_maxplayers(); id++)
	{
		if(is_user_alive(id) && fm_entity_see(g_Apache, id))
			iAlive++
		
		if(iAlive == target_index)
			return id;
	}
	
	return -1;
}

GetAliveCountLaser()
{
	new iAlive
	
	for(new id = 1; id <= get_maxplayers(); id++)
	{
		if(is_user_alive(id) && fm_entity_see(g_Apache, id))
			iAlive++
	}
	
	return iAlive;
}

public bool:fm_entity_see(entindex1, entindex2)
{
	if (!entindex1 || !entindex2)
		return false

	if (pev_valid(entindex1) && pev_valid(entindex1))
	{
		new flags = pev(entindex1, pev_flags)
		if (flags & EF_NODRAW || flags & FL_NOTARGET)
		{
			return false
		}

		new Float:lookerOrig[3]
		new Float:targetBaseOrig[3]
		new Float:targetOrig[3]
		new Float:temp[3]

		pev(entindex1, pev_origin, lookerOrig)
		pev(entindex1, pev_view_ofs, temp)
		lookerOrig[0] += temp[0]
		lookerOrig[1] += temp[1]
		lookerOrig[2] += temp[2]

		pev(entindex2, pev_origin, targetBaseOrig)
		pev(entindex2, pev_view_ofs, temp)
		targetOrig[0] = targetBaseOrig [0] + temp[0]
		targetOrig[1] = targetBaseOrig [1] + temp[1]
		targetOrig[2] = targetBaseOrig [2] + temp[2]

		engfunc(EngFunc_TraceLine, lookerOrig, targetOrig, 0, entindex1, 0) //  checks the had of seen player
		if (get_tr2(0, TraceResult:TR_InOpen) && get_tr2(0, TraceResult:TR_InWater))
		{
			return false
		} 
		else 
		{
			new Float:flFraction
			get_tr2(0, TraceResult:TR_flFraction, flFraction)
			if (flFraction == 1.0 || (get_tr2(0, TraceResult:TR_pHit) == entindex2))
			{
				return true
			}
			else
			{
				targetOrig[0] = targetBaseOrig [0]
				targetOrig[1] = targetBaseOrig [1]
				targetOrig[2] = targetBaseOrig [2]
				engfunc(EngFunc_TraceLine, lookerOrig, targetOrig, 0, entindex1, 0) //  checks the body of seen player
				get_tr2(0, TraceResult:TR_flFraction, flFraction)
				if (flFraction == 1.0 || (get_tr2(0, TraceResult:TR_pHit) == entindex2))
				{
					return true
				}
				else
				{
					targetOrig[0] = targetBaseOrig [0]
					targetOrig[1] = targetBaseOrig [1]
					targetOrig[2] = targetBaseOrig [2] - 17.0
					engfunc(EngFunc_TraceLine, lookerOrig, targetOrig, 0, entindex1, 0) //  checks the legs of seen player
					get_tr2(0, TraceResult:TR_flFraction, flFraction)
					if (flFraction == 1.0 || (get_tr2(0, TraceResult:TR_pHit) == entindex2))
					{
						return true
					}
				}
			}
		}
	}
	return false
}

stock __dhud_color;
stock __dhud_x;
stock __dhud_y;
stock __dhud_effect;
stock __dhud_fxtime;
stock __dhud_holdtime;
stock __dhud_fadeintime;
stock __dhud_fadeouttime;
stock __dhud_reliable;

stock set_dhudmessage( red = 0, green = 160, blue = 0, Float:x = -1.0, Float:y = 0.65, effects = 2, Float:fxtime = 6.0, Float:holdtime = 3.0, Float:fadeintime = 0.1, Float:fadeouttime = 1.5, bool:reliable = false )
{
	#define clamp_byte(%1)       ( clamp( %1, 0, 255 ) )
	#define pack_color(%1,%2,%3) ( %3 + ( %2 << 8 ) + ( %1 << 16 ) )

	__dhud_color       = pack_color( clamp_byte( red ), clamp_byte( green ), clamp_byte( blue ) );
	__dhud_x           = _:x;
	__dhud_y           = _:y;
	__dhud_effect      = effects;
	__dhud_fxtime      = _:fxtime;
	__dhud_holdtime    = _:holdtime;
	__dhud_fadeintime  = _:fadeintime;
	__dhud_fadeouttime = _:fadeouttime;
	__dhud_reliable    = _:reliable;

	return 1;
}

stock show_dhudmessage( index, const message[], any:... )
{
	new buffer[ 200 ];
	new numArguments = numargs();

	if( numArguments == 2 )
	{
		send_dhudMessage( index, message );
	}
	else if( index || numArguments == 3 )
	{
		vformat( buffer, charsmax( buffer ), message, 3 );
		send_dhudMessage( index, buffer );
	}
	else
	{
		new playersList[ 32 ], numPlayers;
		get_players( playersList, numPlayers, "ch" );
		if( !numPlayers )
		{
			return 0;
		}
	
		new Array:handleArrayML = ArrayCreate();
		for( new i = 2, j; i < numArguments; i++ )
		{
			if( getarg( i ) == LANG_PLAYER )
			{
				while( ( buffer[ j ] = getarg( i + 1, j++ ) ) ) {}
				j = 0;
			
				if( GetLangTransKey( buffer ) != TransKey_Bad )
				{
					ArrayPushCell( handleArrayML, i++ );
				}
			}
		}

		new size = ArraySize( handleArrayML );

		if( !size )
		{
			vformat( buffer, charsmax( buffer ), message, 3 );
			send_dhudMessage( index, buffer );
		}
		else
		{
			for( new i = 0, j; i < numPlayers; i++ )
			{
				index = playersList[ i ];
	
				for( j = 0; j < size; j++ )
				{
					setarg( ArrayGetCell( handleArrayML, j ), 0, index );
				}
	
				vformat( buffer, charsmax( buffer ), message, 3 );
				send_dhudMessage( index, buffer );
				}
			}

		ArrayDestroy( handleArrayML );
	}

	return 1;
}

stock send_dhudMessage( const index, const message[] )
{
	message_begin( __dhud_reliable ? ( index ? MSG_ONE : MSG_ALL ) : ( index ? MSG_ONE_UNRELIABLE : MSG_BROADCAST ), SVC_DIRECTOR, _, index );
	{
		write_byte( strlen( message ) + 31 );
		write_byte( DRC_CMD_MESSAGE );
		write_byte( __dhud_effect );
		write_long( __dhud_color );
		write_long( __dhud_x );
		write_long( __dhud_y );
		write_long( __dhud_fadeintime );
		write_long( __dhud_fadeouttime );
		write_long( __dhud_holdtime );
		write_long( __dhud_fxtime );
		write_string( message );
	}
	message_end();
}

/*
stock avelocity(Ent)
{
	new Float:Angle_Player[3], Float:Angle_Boss[3], Float:Vector[3], Float:Velocity[3]
	new Float:Origin1[3], Float:Origin2[3]
	pev(Ent, pev_angles, Angle_Boss)
	pev(Ent, pev_origin, Origin1)
	pev(g_ApacheTarget, pev_origin, Origin2)
	xs_vec_sub(Origin2, Origin1, Vector)
	vector_to_angle(Vector, Angle_Player)
	Velocity[1] = Angle_Player[1] - Angle_Boss[1]
	Velocity[0] = Angle_Player[0] - Angle_Boss[0]
	set_pev(Ent, pev_avelocity, Velocity)

	if(Angle_Boss[0] <=  280.0)
		g_ApacheTarget = GetRandomAlive(random_num(1, GetAliveCount()))
}
*/

stock avelocity(Ent)
{
	if(!pev_valid(Ent)) return
	if(!is_user_alive(g_ApacheTarget)) 
	{
		g_ApacheTarget = GetRandomAlive(random_num(1, GetAliveCount()))
		//return
	}
	new Float:angle, Float:AngleZ, Float:Angle_Player[3]
	new Float:v_length1, Float:v_length2
	new Float:up[2] = { 0.0, 1.0 }
	new Float:vector1[3], Float:vector2[3], Float:vector3[2], Float:MegaVector[3]
	new Float:target_start[3], Float:target_end[3], Float:view_angle[3]
	new Float:scalar_mul_vectors, Float:scalar_mul_vectors_2
	new Float:avel[3]
	//targets
	pev(Ent, pev_origin, target_start)	 //start
	pev(g_ApacheTarget, pev_origin, target_end); //end
	
	// "Z"
	xs_vec_sub(target_end, target_start, MegaVector)
	vector_to_angle(MegaVector, Angle_Player)
	
	//view angles a given player
	pev(Ent, pev_angles, view_angle)
	xs_vec_sub(target_end, target_start, vector1);
	angle_vector(view_angle, 1, vector2);
		
	vector1[2] = 0.0;
	vector2[2] = 0.0;
	
	v_length1 = vector_length(vector1);
	v_length2 = vector_length(vector2);
	
	scalar_mul_vectors = vector1[0] * vector2[0] + vector1[1] * vector2[1];
	
	angle = floatacos(scalar_mul_vectors / (v_length1 * v_length2), degrees)
	
	vector3[0] = vector1[1] * vector2[2] - vector1[2] * vector2[1];
	vector3[1] = vector1[1] * vector2[0] - vector1[0] * vector2[1];
	
	scalar_mul_vectors_2 = vector3[0] * up[0] + vector3[1] * up[1];
	
	if(scalar_mul_vectors_2 < 0.0) angle *= -1
	
	AngleZ = Angle_Player[0] - view_angle[0]
	
	avel[0] = AngleZ;
	avel[1] = angle;
	avel[2] = 0.0;
	
	set_pev(Ent, pev_avelocity, avel)
}

stock expl(Float:Orig[3])
{
	message_begin(MSG_BROADCAST,SVC_TEMPENTITY)
	write_byte(TE_EXPLOSION)
	engfunc(EngFunc_WriteCoord, Orig[0])  
	engfunc(EngFunc_WriteCoord, Orig[1])
	engfunc(EngFunc_WriteCoord, Orig[2])
	write_short(g_Sprite[1])
	write_byte(apache_finalexpl ? 400 : 40)
	write_byte(20)
	write_byte(0)
	message_end()
}

stock ApacheSound(Ent, Sound)
	engfunc(EngFunc_EmitSound, Ent, CHAN_AUTO, SoundList[_:Sound], VOL_NORM, ATTN_NORM, 0, PITCH_NORM)

stock Wreck(Float:Origin[3], Velo[3], Float:ADD, Size[3], RandomVelocity, Num, Life, Flag, Model)
{	
	message_begin(MSG_BROADCAST, SVC_TEMPENTITY)
	write_byte(TE_BREAKMODEL)
	engfunc(EngFunc_WriteCoord, Origin[0]) // Pos.X
	engfunc(EngFunc_WriteCoord, Origin[1]) // Pos Y
	engfunc(EngFunc_WriteCoord, Origin[2] + ADD) // Pos.Z
	engfunc(EngFunc_WriteCoord, Size[0]) // Size X
	engfunc(EngFunc_WriteCoord, Size[1]) // Size Y
	engfunc(EngFunc_WriteCoord, Size[2]) // Size Z
	engfunc(EngFunc_WriteCoord, Velo[0]) // Velocity X
	engfunc(EngFunc_WriteCoord, Velo[1]) // Velocity Y
	engfunc(EngFunc_WriteCoord, Velo[2]) // Velocity Z
	write_byte(RandomVelocity) // Random velocity
	write_short(Model) // Model/Sprite index
	write_byte(Num) // Num
	write_byte(Life) // Life
	write_byte(Flag) // Flags ( 0x02 )
	message_end()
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
