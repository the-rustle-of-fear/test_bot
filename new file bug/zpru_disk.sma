/*================================================================================
	[ZPRU] Занятое место: команда zpru_disk (консоль владельца)
	--------------------------------------------------------------------
	Показывает размер основных папок мода (cstrike): карты, модели, звуки, спрайты, плагины, логи...
	ЧЕСТНО: AMX Mod X не умеет узнавать СВОБОДНОЕ место на диске - это можно посмотреть только в Windows
	(Проводник -> Диск C: -> свойства). Здесь - сколько занимают ваши папки.
================================================================================*/

#include <amxmodx>
#include <amxmisc>
#include <file>

#define PLUGIN_NAME		"[ZPRU] Disk usage"
#define PLUGIN_VER		"1.0"

public plugin_init()
{
	register_plugin(PLUGIN_NAME, PLUGIN_VER, "ZPRU")
	register_concmd("zpru_disk", "cmd_disk", ADMIN_RCON, "- сколько места занимают папки сервера")
}

DirSize(path[], depth = 0)
{
	new total, file[96], full[256], FileType:type
	new dh = open_dir(path, file, charsmax(file), type)
	if (!dh)
		return 0
	do
	{
		if (file[0] == '.')
			continue
		formatex(full, charsmax(full), "%s/%s", path, file)
		if (type == FileType_Directory)
		{
			if (depth < 6)
				total += DirSize(full, depth + 1)
		}
		else
			total += file_size(full)
	}
	while (next_file(dh, file, charsmax(file), type))
	close_dir(dh)
	return total
}

public cmd_disk(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED
	new const dirs[][] = { "maps", "models", "sound", "sprites", "addons/amxmodx/plugins", "addons/amxmodx/data", "addons/amxmodx/logs", "addons/yapb", "logs", "demos", "gfx", "resource" }
	new total, size, tmp[64]
	console_print(id, "[ZPRU] Размеры папок cstrike/ (МБ):")
	for (new i = 0; i < sizeof dirs; i++)
	{
		copy(tmp, charsmax(tmp), dirs[i])
		size = DirSize(tmp)
		total += size
		console_print(id, "  %-26s %8.2f", dirs[i], float(size) / 1048576.0)
	}
	console_print(id, "  %-26s %8.2f", "ИТОГО (перечисленное)", float(total) / 1048576.0)
	console_print(id, "[ZPRU] Свободное место на диске смотри в Windows: AMXX его узнать не может.")
	return PLUGIN_HANDLED
}
