/*
 * ZPRU effects library (zpru_fx.inc) - v1.0.0
 * Visual effects drawn by code with temp entities. They need NO files except one optional
 * sprite handle (use the stock sprites/ledglow.spr for everything: same file = no extra precache slot).
 * All origins are integer world coordinates, as filled by get_user_origin().
 */
#if defined _zpru_fx_included
	#endinput
#endif
#define _zpru_fx_included

#include <amxmodx>

/* One-shot coloured light (call it from a repeating task for an aura). life in 0.1 s. */
stock zpru_fx_aura(const origin[3], r, g, b, radius = 20, life = 3)
{
	message_begin(MSG_PVS, SVC_TEMPENTITY, origin);
	write_byte(TE_DLIGHT);
	write_coord(origin[0]);
	write_coord(origin[1]);
	write_coord(origin[2]);
	write_byte(radius);
	write_byte(r);
	write_byte(g);
	write_byte(b);
	write_byte(life);
	write_byte(0);
	message_end();
}

/* Short bright flash that fades out. */
stock zpru_fx_flash(const origin[3], r, g, b, radius = 30, life = 8, decay = 20)
{
	message_begin(MSG_PVS, SVC_TEMPENTITY, origin);
	write_byte(TE_DLIGHT);
	write_coord(origin[0]);
	write_coord(origin[1]);
	write_coord(origin[2]);
	write_byte(radius);
	write_byte(r);
	write_byte(g);
	write_byte(b);
	write_byte(life);
	write_byte(decay);
	message_end();
}

/* Engine sparks, no sprite needed. */
stock zpru_fx_sparks(const origin[3])
{
	message_begin(MSG_PVS, SVC_TEMPENTITY, origin);
	write_byte(TE_SPARKS);
	write_coord(origin[0]);
	write_coord(origin[1]);
	write_coord(origin[2]);
	message_end();
}

/* Straight line between two points. noise > 0 makes it jagged (lightning look). life in 0.1 s. */
stock zpru_fx_beam(const from[3], const to[3], sprite, r, g, b, width = 6, noise = 0, life = 3, bright = 200)
{
	if (!sprite)
		return;
	message_begin(MSG_PVS, SVC_TEMPENTITY, to);
	write_byte(TE_BEAMPOINTS);
	write_coord(from[0]);
	write_coord(from[1]);
	write_coord(from[2]);
	write_coord(to[0]);
	write_coord(to[1]);
	write_coord(to[2]);
	write_short(sprite);
	write_byte(0);
	write_byte(0);
	write_byte(life);
	write_byte(width);
	write_byte(noise);
	write_byte(r);
	write_byte(g);
	write_byte(b);
	write_byte(bright);
	write_byte(0);
	message_end();
}

/* Expanding ring on the floor. life in 0.1 s. */
stock zpru_fx_ring(const origin[3], sprite, r, g, b, radius = 120, life = 6, width = 14, bright = 200)
{
	if (!sprite)
		return;
	message_begin(MSG_PVS, SVC_TEMPENTITY, origin);
	write_byte(TE_BEAMCYLINDER);
	write_coord(origin[0]);
	write_coord(origin[1]);
	write_coord(origin[2]);
	write_coord(origin[0]);
	write_coord(origin[1]);
	write_coord(origin[2] + radius);
	write_short(sprite);
	write_byte(0);
	write_byte(0);
	write_byte(life);
	write_byte(width);
	write_byte(0);
	write_byte(r);
	write_byte(g);
	write_byte(b);
	write_byte(bright);
	write_byte(0);
	message_end();
}

/* Lightning bolt from the sky onto the point: jagged beam + sparks + flash. */
stock zpru_fx_lightning(const origin[3], sprite, r, g, b)
{
	new top[3];
	top[0] = origin[0] + 150;
	top[1] = origin[1] + 150;
	top[2] = origin[2] + 800;
	zpru_fx_beam(top, origin, sprite, r, g, b, 20, 30, 5, 220);
	zpru_fx_sparks(origin);
	zpru_fx_flash(origin, r, g, b, 40, 6, 25);
}

/* Glowing trail behind an entity (seen by other players, not in your own first-person view). life in 0.1 s. */
stock zpru_fx_trail(ent, sprite, r, g, b, life = 8, width = 8, bright = 200)
{
	if (!sprite)
		return;
	message_begin(MSG_BROADCAST, SVC_TEMPENTITY);
	write_byte(TE_BEAMFOLLOW);
	write_short(ent);
	write_short(sprite);
	write_byte(life);
	write_byte(width);
	write_byte(r);
	write_byte(g);
	write_byte(b);
	write_byte(bright);
	message_end();
}

/* A vertical beam column on a point, drawn for ONE player only (editor markers). Call it about once a second. */
stock zpru_fx_marker(target, const origin[3], sprite, r, g, b, height = 72, width = 8)
{
	if (!sprite)
		return;
	message_begin(MSG_ONE_UNRELIABLE, SVC_TEMPENTITY, _, target);
	write_byte(TE_BEAMPOINTS);
	write_coord(origin[0]);
	write_coord(origin[1]);
	write_coord(origin[2]);
	write_coord(origin[0]);
	write_coord(origin[1]);
	write_coord(origin[2] + height);
	write_short(sprite);
	write_byte(0);
	write_byte(0);
	write_byte(11);
	write_byte(width);
	write_byte(0);
	write_byte(r);
	write_byte(g);
	write_byte(b);
	write_byte(200);
	write_byte(0);
	message_end();
}

/* Short glowing bolt from a player's eyes to where his aim lands, with sparks at the impact (weapon tracer). */
stock zpru_fx_tracer(id, sprite, r, g, b, width = 5, life = 2)
{
	new from[3], to[3];
	get_user_origin(id, from, 1);
	get_user_origin(id, to, 3);
	from[2] -= 6;
	zpru_fx_beam(from, to, sprite, r, g, b, width, 0, life, 220);
	zpru_fx_sparks(to);
}

/* Camera shake for one player (explosions). amplitude in units, duration in seconds, frequency in Hz. */
stock zpru_fx_shake(target, Float:amplitude = 8.0, Float:duration = 1.0, Float:frequency = 2.0)
{
	message_begin(MSG_ONE_UNRELIABLE, get_user_msgid("ScreenShake"), _, target);
	write_short(floatround(amplitude * 4096.0));
	write_short(floatround(duration * 4096.0));
	write_short(floatround(frequency * 256.0));
	message_end();
}
