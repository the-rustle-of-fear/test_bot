//-----------
// [ZL] CvarSystem
//
// NPC Forum
// http://zombielite.Ru/
//--
// By Alexander.3
// http://Alexander3.Ru/

#include < amxmodx >
#include < dhudmessage >

#define NAME 			"[ZL] CvarSystem"
#define VERSION			"1.0"
#define AUTHOR			"Alexander.3"

native zl_boss_map()

public plugin_init() {
	register_plugin(NAME, VERSION, AUTHOR)
	
	set_task(1.0, "ChangeCvars" ,_ ,_ ,_ ,"b")
}

public ChangeCvars() {
	if (zl_boss_map() == 8) {
		set_cvar_num("sv_noroundend", 1)
		set_cvar_string("zp_lighting", "e")
		set_dhudmessage(255, 50, 10, -1.0, 0.0, 0, 6.0, 1.1, 0.0, 0.0, false) 
		show_dhudmessage(0, "[Убить Диона: 2500 рублей|150 опыта]")
	}
	else if (zl_boss_map() == 7) {
		set_cvar_num("sv_noroundend", 1)
		set_cvar_string("zp_lighting", "f")
		set_dhudmessage(255, 140, 0, -1.0, 0.0, 0, 6.0, 1.1, 0.0, 0.0, false) 
		show_dhudmessage(0, "[Убить Скорпиона: 2500 рублей|150 опыта]")
	}
	else if (zl_boss_map() == 4) {
		set_cvar_num("sv_noroundend", 1)
		set_cvar_string("zp_lighting", "f")
		set_dhudmessage(240, 150, 10, -1.0, 0.0, 0, 6.0, 1.1, 0.0, 0.0, false) 
		show_dhudmessage(0, "[Убить Ревенанта: 2500 рублей|150 опыта]")
	}
	else if (zl_boss_map() == 3) {
		set_cvar_num("sv_noroundend", 1)
		set_cvar_string("zp_lighting", "f")
		set_dhudmessage(255, 200, 50, -1.0, 0.0, 0, 6.0, 1.1, 0.0, 0.0, false) 
		show_dhudmessage(0, "[Убить Ангру: 2500 рублей|150 опыта]")
	}
	else if (zl_boss_map() == 2) {
		set_cvar_num("sv_noroundend", 1)
		set_cvar_string("zp_lighting", "f")
		set_dhudmessage(255, 150, 20, -1.0, 0.0, 0, 6.0, 1.1, 0.0, 0.0, false) 
		show_dhudmessage(0, "[Убить Пришельца: 2500 рублей|150 опыта]")
	}
	else if (zl_boss_map() == 1) {
		set_cvar_num("sv_noroundend", 1)
		set_cvar_string("zp_lighting", "f")
		set_dhudmessage(255, 255, 10, -1.0, 0.0, 0, 6.0, 1.1, 0.0, 0.0, false) 
		show_dhudmessage(0, "[Убить Оберона: 2500 рублей|150 опыта]")
	}else {
		set_cvar_num("sv_noroundend", 0)
		set_cvar_string("zp_lighting", "d")
	}
}
/* AMXX-Studio Notes - DO NOT MODIFY BELOW HERE
*{\\ rtf1\\ ansi\\ deff0{\\ fonttbl{\\ f0\\ fnil Tahoma;}}\n\\ viewkind4\\ uc1\\ pard\\ lang1049\\ f0\\ fs16 \n\\ par }
*/
