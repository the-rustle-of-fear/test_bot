
/*
 * ZPRU movement helpers (zpru_move.inc) - v1.0.0
 * Blink (short-range teleport along the aim) and wall climbing, for boss abilities.
 * Stocks only, no files, no natives. Needs fakemeta in the including plugin's module list.
 */
#if defined _zpru_move_included
	#endinput
#endif
#define _zpru_move_included

#include <amxmodx>
#include <fakemeta>

/* true when a player standing at origin would be inside a wall or another solid thing. */
stock bool:zpru_move_is_stuck(id, const Float:origin[3])
{
	engfunc(EngFunc_TraceHull, origin, origin, 0, (pev(id, pev_flags) & FL_DUCKING) ? HULL_HEAD : HULL_HUMAN, id, 0);
	if (get_tr2(0, TR_StartSolid) || get_tr2(0, TR_AllSolid) || !get_tr2(0, TR_InOpen))
		return true;
	return false;
}

/*
 * Finds a safe blink target along the player's aim (up to range units). If the line hits a wall the target is
 * pushed 40 units away from it; if that spot is blocked it tries shorter jumps (80%, 60%, 40% of the distance).
 * Fills dest and returns true, or returns false when no safe spot exists.
 */
stock bool:zpru_move_find_blink(id, Float:range, Float:dest[3])
{
	new Float:origin[3], Float:ang[3], Float:dir[3], Float:end[3], Float:normal[3], Float:frac, i;
	pev(id, pev_origin, origin);
	pev(id, pev_v_angle, ang);
	angle_vector(ang, ANGLEVECTOR_FORWARD, dir);
	for (i = 0; i < 3; i++)
		end[i] = origin[i] + dir[i] * range;

	engfunc(EngFunc_TraceLine, origin, end, IGNORE_MONSTERS, id, 0);
	get_tr2(0, TR_flFraction, frac);
	new bool:hit = (frac < 1.0);
	if (hit)
		get_tr2(0, TR_vecPlaneNormal, normal);

	new Float:scale, Float:pos[3];
	for (i = 0; i < 4; i++)
	{
		scale = frac * (1.0 - 0.2 * float(i));
		if (scale * range < 64.0)
			break;
		pos[0] = origin[0] + dir[0] * range * scale;
		pos[1] = origin[1] + dir[1] * range * scale;
		pos[2] = origin[2] + dir[2] * range * scale;
		if (hit && i == 0)
		{
			pos[0] += normal[0] * 40.0;
			pos[1] += normal[1] * 40.0;
			pos[2] += normal[2] * 40.0;
		}
		if (!zpru_move_is_stuck(id, pos))
		{
			dest[0] = pos[0];
			dest[1] = pos[1];
			dest[2] = pos[2];
			return true;
		}
	}
	return false;
}

/* true when a wall is within reach in front of the player (horizontal check). */
stock bool:zpru_move_near_wall(id, Float:reach = 40.0)
{
	new Float:origin[3], Float:ang[3], Float:dir[3], Float:end[3], Float:frac;
	pev(id, pev_origin, origin);
	pev(id, pev_v_angle, ang);
	ang[0] = 0.0;
	angle_vector(ang, ANGLEVECTOR_FORWARD, dir);
	end[0] = origin[0] + dir[0] * reach;
	end[1] = origin[1] + dir[1] * reach;
	end[2] = origin[2];
	engfunc(EngFunc_TraceLine, origin, end, IGNORE_MONSTERS, id, 0);
	get_tr2(0, TR_flFraction, frac);
	return (frac < 1.0);
}

/*
 * Wall climb, call every frame while the climb key is held: in the air next to a wall, W moves along the view
 * direction (look up to go up), S backwards, no key holds the player in place. Returns true while climbing.
 */
stock bool:zpru_move_climb(id, buttons, Float:speed)
{
	if ((pev(id, pev_flags) & FL_ONGROUND) || !zpru_move_near_wall(id))
		return false;

	new Float:vel[3];
	if (buttons & (IN_FORWARD | IN_BACK))
	{
		new Float:ang[3];
		pev(id, pev_v_angle, ang);
		angle_vector(ang, ANGLEVECTOR_FORWARD, vel);
		new Float:s = (buttons & IN_FORWARD) ? speed : -speed;
		vel[0] *= s;
		vel[1] *= s;
		vel[2] *= s;
	}
	set_pev(id, pev_velocity, vel);
	return true;
}

/* Flight: sets the velocity along the view direction (look up to climb). Call every frame while flying. */
stock zpru_move_fly(id, Float:speed)
{
	new Float:ang[3], Float:vel[3];
	pev(id, pev_v_angle, ang);
	angle_vector(ang, ANGLEVECTOR_FORWARD, vel);
	vel[0] *= speed;
	vel[1] *= speed;
	vel[2] *= speed;
	set_pev(id, pev_velocity, vel);
}
 

/* ---------------------------------------------------------------------------
 * Полёт (добавлено в 1.1.0, обратносовместимо)
 *
 * zpru_move_fly() выше просто ПЕРЕЗАПИСЫВАЕТ скорость. Гравитация остаётся,
 * и между вызовами игрока тянет вниз. Снаружи это выглядит как «подпрыгнул и
 * упал», а не «полетел». Для настоящего полёта нужна гравитация 0.
 *
 * Порядок: fly_start(id) -> fly_update(id, speed) каждый тик -> fly_stop(id, gravity)
 * ------------------------------------------------------------------------- */

stock zpru_move_fly_start(id)
{
	set_pev(id, pev_gravity, 0.0);
	set_pev(id, pev_flags, pev(id, pev_flags) & ~FL_ONGROUND);
}

/* speed - юнитов в секунду. Направление берётся из взгляда, включая наклон. */
stock zpru_move_fly_update(id, Float:speed)
{
	new Float:ang[3], Float:vel[3];
	pev(id, pev_v_angle, ang);
	angle_vector(ang, ANGLEVECTOR_FORWARD, vel);
	vel[0] *= speed;
	vel[1] *= speed;
	vel[2] *= speed;
	set_pev(id, pev_velocity, vel);
}

/* gravity - то, что должно быть у игрока после посадки (обычно 1.0) */
stock zpru_move_fly_stop(id, Float:gravity)
{
	if (!is_user_alive(id))
		return;
	set_pev(id, pev_gravity, (gravity > 0.0) ? gravity : 1.0);
	new Float:vel[3];
	pev(id, pev_velocity, vel);
	vel[2] = 0.0;
	set_pev(id, pev_velocity, vel);
}
