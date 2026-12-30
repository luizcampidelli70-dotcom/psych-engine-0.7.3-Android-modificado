package states;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.util.FlxColor;
import openfl.display.BitmapData;
import openfl.geom.Point;
import openfl.geom.Rectangle;
import openfl.utils.Assets;
#if android
import android.FlxVirtualPad;
#end

private class CelesteEntity
{
	public var type:String;
	public var x:Float = 0;
	public var y:Float = 0;
	public var spdX:Float = 0;
	public var spdY:Float = 0;
	public var spr:Int = 1;
	public var flipX:Bool = false;
	public var flipY:Bool = false;
	public var hitX:Int = 0;
	public var hitY:Int = 0;
	public var hitW:Int = 8;
	public var hitH:Int = 8;
	public var solid:Bool = false;
	public var active:Bool = true;
	public var timer:Float = 0;
	public var state:Int = 0;
	public var startY:Float = 0;
	public var dir:Int = 1;

	public function new(type:String, x:Float, y:Float)
	{
		this.type = type;
		this.x = x;
		this.y = y;
		this.startY = y;
	}
}

class CelesteState extends MusicBeatState
{
	// PICO-8 16-color palette
	static final PAL:Array<Int> = [
		0xFF000000, 0xFF1D2B53, 0xFF7E2553, 0xFF008751,
		0xFFAB5236, 0xFF5F574F, 0xFFC2C3C7, 0xFFFFF1E8,
		0xFFFF004D, 0xFFFFA300, 0xFFFFEC27, 0xFF00E436,
		0xFF29ADFF, 0xFF83769C, 0xFFFF77A8, 0xFFFFCCAA
	];

	var bg:FlxSprite;
	var screenSpr:FlxSprite;
	var screenBmp:BitmapData;
	var sheetBmp:BitmapData;
	#if android
	var virtualPad:FlxVirtualPad;
	#end

	// PICO-8 parsed data
	var mapData:Array<Int> = [];
	var flagData:Array<Int> = [];
	var gfxLoaded:Bool = false;

	// Game state
	var inTitle:Bool = true;
	var roomX:Int = 0;
	var roomY:Int = 0;
	var levelIndex:Int = 0;
	var frames:Int = 0;
	var freeze:Int = 0;
	var shake:Int = 0;
	var deaths:Int = 0;
	var maxDjump:Int = 1;
	var gotFruit:Array<Bool> = [];
	var fruitCount:Int = 0;

	// Player
	var px:Float = 16;
	var py:Float = 80;
	var pspdX:Float = 0;
	var pspdY:Float = 0;
	var pflipX:Bool = false;
	var pspr:Int = 1;
	var pgrace:Int = 0;
	var pjbuffer:Int = 0;
	var pdjump:Int = 1;
	var pdashTime:Int = 0;
	var pdashEffect:Int = 0;
	var pdashTargetX:Float = 0;
	var pdashTargetY:Float = 0;
	var pdead:Bool = false;
	var pdeadTimer:Int = 0;
	var phair:Array<{x:Float, y:Float}> = [];

	// Entities & particles
	var entities:Array<CelesteEntity> = [];
	var particles:Array<{x:Float, y:Float, dx:Float, dy:Float, s:Float, c:Int}> = [];

	// Input edge tracking
	var prevJump:Bool = false;
	var prevDash:Bool = false;
	var accum:Float = 0;

	override function create()
	{
		super.create();

		bg = new FlxSprite(0, 0).loadGraphic(Paths.image('celeste/consolebg'));
		bg.setGraphicSize(FlxG.width, FlxG.height);
		bg.updateHitbox();
		bg.antialiasing = false;
		add(bg);

		screenBmp = new BitmapData(128, 128, false, 0xFF000000);
		screenSpr = new FlxSprite(0, 0);
		screenSpr.loadGraphic(screenBmp);
		screenSpr.antialiasing = false;
		// Fit cleanly inside CRT area of consolebg
		var scale:Float = Math.min(FlxG.width * 0.45 / 128, FlxG.height * 0.78 / 128);
		screenSpr.scale.set(scale, scale);
		screenSpr.updateHitbox();
		screenSpr.screenCenter();
		add(screenSpr);

		#if android
		virtualPad = new FlxVirtualPad(FULL, A_B_C);
		virtualPad.alpha = 0.65;
		add(virtualPad);
		#end

		for (i in 0...32)
			gotFruit.push(false);
		for (i in 0...5)
			phair.push({x: px, y: py});
		for (i in 0...25)
			particles.push({x: Math.random() * 128, y: Math.random() * 128, dx: 0.4 + Math.random() * 0.8, dy: 0.1 + Math.random() * 0.2, s: Math.random() * 1.5, c: 6});

		parseP8();
	}

	function parseP8()
	{
		var raw:String = null;
		var candidates = [
			"assets/data/celeste/celeste.p8",
			"assets/preload/data/celeste/celeste.p8"
		];
		for (c in candidates)
		{
			if (Assets.exists(c))
			{
				raw = Assets.getText(c);
				break;
			}
		}
		if (raw == null) return;

		var lines = raw.split("\n");
		var section = "";
		var gfxLines:Array<String> = [];
		var gffLines:Array<String> = [];
		var mapLines:Array<String> = [];

		for (line in lines)
		{
			var t = StringTools.trim(line);
			if (StringTools.startsWith(t, "__") && StringTools.endsWith(t, "__"))
			{
				section = t;
				continue;
			}
			if (t.length == 0) continue;
			switch (section)
			{
				case "__gfx__": gfxLines.push(t);
				case "__gff__": gffLines.push(t);
				case "__map__": mapLines.push(t);
			}
		}

		// Build 128x128 sprite sheet from __gfx__
		sheetBmp = new BitmapData(128, 128, true, 0x00000000);
		for (y in 0...Std.int(Math.min(128, gfxLines.length)))
		{
			var row = gfxLines[y];
			for (x in 0...Std.int(Math.min(128, row.length)))
			{
				var c = Std.parseInt("0x" + row.charAt(x));
				if (c != null && c > 0 && c < 16)
					sheetBmp.setPixel32(x, y, PAL[c]);
			}
		}

		// Parse __gff__ sprite flags (256 bytes)
		flagData = [for (i in 0...256) 0];
		var gffAll = gffLines.join("");
		var idx = 0;
		var pos = 0;
		while (pos + 1 < gffAll.length && idx < 256)
		{
			var v = Std.parseInt("0x" + gffAll.substr(pos, 2));
			flagData[idx] = (v != null) ? v : 0;
			idx++;
			pos += 2;
		}

		// Parse __map__ (128x32 bytes)
		mapData = [for (i in 0...128 * 32) 0];
		for (y in 0...Std.int(Math.min(32, mapLines.length)))
		{
			var row = mapLines[y];
			for (x in 0...128)
			{
				if (x * 2 + 1 < row.length)
				{
					var v = Std.parseInt("0x" + row.substr(x * 2, 2));
					mapData[y * 128 + x] = (v != null) ? v : 0;
				}
			}
		}

		gfxLoaded = true;
	}

	inline function mget(x:Int, y:Int):Int
	{
		if (x < 0 || y < 0 || x >= 128 || y >= 32) return 0;
		return mapData[y * 128 + x];
	}

	inline function fget(tile:Int, bit:Int):Bool
	{
		if (tile < 0 || tile >= flagData.length) return false;
		return (flagData[tile] & (1 << bit)) != 0;
	}

	function loadRoom(rx:Int, ry:Int)
	{
		roomX = rx;
		roomY = ry;
		levelIndex = ry * 8 + rx;
		entities = [];
		pdead = false;
		pdeadTimer = 0;
		pdashTime = 0;
		pdjump = maxDjump;
		pspdX = 0;
		pspdY = 0;

		var spawnFound = false;
		for (ty in 0...16)
		{
			for (tx in 0...16)
			{
				var t = mget(rx * 16 + tx, ry * 16 + ty);
				var wx = tx * 8;
				var wy = ty * 8;
				if (t == 1)
				{
					px = wx;
					py = wy;
					spawnFound = true;
				}
				else if (t == 18) // spring
				{
					var e = new CelesteEntity("spring", wx, wy);
					e.spr = 18;
					entities.push(e);
				}
				else if (t == 22) // balloon
				{
					var e = new CelesteEntity("balloon", wx, wy);
					e.spr = 22;
					entities.push(e);
				}
				else if (t == 23) // fall_floor
				{
					var e = new CelesteEntity("fall_floor", wx, wy);
					e.spr = 23;
					e.solid = true;
					entities.push(e);
				}
				else if (t == 26 && !gotFruit[levelIndex]) // fruit
				{
					var e = new CelesteEntity("fruit", wx, wy);
					e.spr = 26;
					entities.push(e);
				}
				else if (t == 28 && !gotFruit[levelIndex]) // fly_fruit
				{
					var e = new CelesteEntity("fruit", wx, wy);
					e.spr = 28;
					entities.push(e);
				}
				else if (t == 118) // flag
				{
					var e = new CelesteEntity("flag", wx, wy);
					e.spr = 118;
					entities.push(e);
				}
			}
		}

		if (!spawnFound)
		{
			px = 16;
			py = 96;
		}
		for (h in phair)
		{
			h.x = px;
			h.y = py;
		}
	}

	function isSolid(x:Float, y:Float, w:Float, h:Float):Bool
	{
		var x0 = Math.floor(x / 8);
		var x1 = Math.floor((x + w - 0.01) / 8);
		var y0 = Math.floor(y / 8);
		var y1 = Math.floor((y + h - 0.01) / 8);
		for (ty in y0...y1 + 1)
		{
			for (tx in x0...x1 + 1)
			{
				if (tx < 0 || tx >= 16) return true;
				if (ty < 0) continue;
				if (ty >= 16) continue;
				if (fget(mget(roomX * 16 + tx, roomY * 16 + ty), 0))
					return true;
			}
		}
		for (e in entities)
		{
			if (e.active && e.solid && x < e.x + 8 && x + w > e.x && y < e.y + 8 && y + h > e.y)
				return true;
		}
		return false;
	}

	function spikesAt(x:Float, y:Float, w:Float, h:Float):Bool
	{
		var x0 = Math.floor(x / 8);
		var x1 = Math.floor((x + w - 0.01) / 8);
		var y0 = Math.floor(y / 8);
		var y1 = Math.floor((y + h - 0.01) / 8);
		for (ty in y0...y1 + 1)
		{
			for (tx in x0...x1 + 1)
			{
				var t = mget(roomX * 16 + tx, roomY * 16 + ty);
				if (t == 17 && y + h >= ty * 8 + 6) return true;
				if (t == 27 && y <= ty * 8 + 2) return true;
				if (t == 43 && x <= tx * 8 + 2) return true;
				if (t == 59 && x + w >= tx * 8 + 6) return true;
			}
		}
		return false;
	}

	function killPlayer()
	{
		if (pdead) return;
		pdead = true;
		pdeadTimer = 25;
		deaths++;
		shake = 8;
	}

	function stepGame()
	{
		frames++;
		var left = FlxG.keys.pressed.LEFT;
		var right = FlxG.keys.pressed.RIGHT;
		var up = FlxG.keys.pressed.UP;
		var down = FlxG.keys.pressed.DOWN;
		var jump = FlxG.keys.pressed.C || FlxG.keys.pressed.Z || FlxG.keys.pressed.SPACE;
		var dash = FlxG.keys.pressed.X;

		#if android
		if (virtualPad != null)
		{
			left = left || virtualPad.buttonLeft.pressed;
			right = right || virtualPad.buttonRight.pressed;
			up = up || virtualPad.buttonUp.pressed;
			down = down || virtualPad.buttonDown.pressed;
			jump = jump || virtualPad.buttonA.pressed;
			dash = dash || virtualPad.buttonB.pressed;
		}
		#end

		var jumpJust = jump && !prevJump;
		var dashJust = dash && !prevDash;
		prevJump = jump;
		prevDash = dash;

		if (inTitle)
		{
			if (jumpJust || dashJust)
			{
				inTitle = false;
				loadRoom(0, 0);
			}
			return;
		}

		if (freeze > 0)
		{
			freeze--;
			return;
		}
		if (shake > 0) shake--;

		if (pdead)
		{
			pdeadTimer--;
			if (pdeadTimer <= 0)
				loadRoom(roomX, roomY);
			return;
		}

		var inputX = (right ? 1 : 0) - (left ? 1 : 0);
		var inputY = (down ? 1 : 0) - (up ? 1 : 0);
		if (inputX != 0) pflipX = inputX < 0;

		var onGround = isSolid(px + 1, py + 8, 6, 1);
		var onWall = isSolid(px + (pflipX ? -1 : 1), py + 2, 8, 5);

		if (onGround)
		{
			pgrace = 6;
			if (pdjump < maxDjump) pdjump = maxDjump;
		}
		else if (pgrace > 0) pgrace--;

		if (jumpJust) pjbuffer = 4;
		else if (pjbuffer > 0) pjbuffer--;

		// Dash
		if (dashJust && pdjump > 0)
		{
			pdjump--;
			pdashTime = 4;
			pdashEffect = 10;
			freeze = 2;
			shake = 4;
			var dx = (inputX == 0 && inputY == 0) ? (pflipX ? -1 : 1) : inputX;
			var dy = inputY;
			var mag = (dx != 0 && dy != 0) ? 0.7071 : 1.0;
			pspdX = dx * 5.0 * mag;
			pspdY = dy * 5.0 * mag;
			pdashTargetX = dx * 2.0 * mag;
			pdashTargetY = dy * 2.0 * mag;
		}

		if (pdashTime > 0)
		{
			pdashTime--;
			if (pdashTime == 0)
			{
				pspdX = pdashTargetX;
				pspdY = pdashTargetY * 0.75;
			}
		}
		else
		{
			// Horizontal move
			var maxRun = 1.0;
			var accel = onGround ? 0.6 : 0.4;
			if (Math.abs(pspdX) > maxRun)
			{
				var dec = 0.15;
				if (pspdX > 0) pspdX = Math.max(maxRun, pspdX - dec);
				else pspdX = Math.min(-maxRun, pspdX + dec);
			}
			else
			{
				if (inputX > 0) pspdX = Math.min(maxRun, pspdX + accel);
				else if (inputX < 0) pspdX = Math.max(-maxRun, pspdX - accel);
				else pspdX *= 0.5;
			}

			// Gravity
			var grav = 0.21;
			var maxFall = (onWall && inputX != 0 && pspdY > 0) ? 0.4 : 2.0;
			if (Math.abs(pspdY) < 0.15) grav *= 0.5;
			pspdY = Math.min(maxFall, pspdY + grav);

			// Jump
			if (pjbuffer > 0)
			{
				if (pgrace > 0)
				{
					pjbuffer = 0;
					pgrace = 0;
					pspdY = -2.0;
				}
				else if (isSolid(px + 2, py + 2, 7, 5)) // right wall
				{
					pjbuffer = 0;
					pspdY = -2.0;
					pspdX = -2.0;
					pflipX = true;
				}
				else if (isSolid(px - 2, py + 2, 7, 5)) // left wall
				{
					pjbuffer = 0;
					pspdY = -2.0;
					pspdX = 2.0;
					pflipX = false;
				}
			}
		}

		// Move X
		var nx = px + pspdX;
		if (!isSolid(nx + 1, py + 2, 6, 6)) px = nx;
		else pspdX = 0;

		// Move Y
		var ny = py + pspdY;
		if (!isSolid(px + 1, ny + 2, 6, 6)) py = ny;
		else pspdY = 0;

		// Bounds / room transitions
		if (py < -4)
		{
			var next = levelIndex + 1;
			if (next < 31)
				loadRoom(next % 8, Std.int(next / 8));
			else
				inTitle = true;
		}
		else if (py > 128 || spikesAt(px + 1, py + 2, 6, 6))
		{
			killPlayer();
		}

		// Entities
		for (e in entities)
		{
			if (!e.active) continue;
			if (e.type == "spring")
			{
				if (e.timer > 0) e.timer--;
				if (e.timer == 0 && Math.abs(px - e.x) < 7 && Math.abs(py - e.y) < 6)
				{
					pspdY = -3.0;
					pdjump = maxDjump;
					e.timer = 10;
				}
			}
			else if (e.type == "balloon")
			{
				if (Math.abs(px - e.x) < 7 && Math.abs(py - e.y) < 7)
				{
					pdjump = maxDjump;
					e.active = false;
					e.timer = 60;
				}
			}
			else if (e.type == "fruit")
			{
				if (Math.abs(px - e.x) < 7 && Math.abs(py - e.y) < 7)
				{
					e.active = false;
					gotFruit[levelIndex] = true;
					fruitCount++;
				}
			}
			else if (e.type == "fall_floor")
			{
				if (e.state == 0 && Math.abs(px - e.x) < 7 && py + 8 >= e.y - 1 && py + 8 <= e.y + 3)
				{
					e.state = 1;
					e.timer = 15;
				}
				else if (e.state == 1)
				{
					e.timer--;
					if (e.timer <= 0)
					{
						e.solid = false;
						e.active = false;
					}
				}
			}
		}

		// Hair follow
		phair[0].x = px + (pflipX ? 2 : -1);
		phair[0].y = py;
		for (i in 1...phair.length)
		{
			phair[i].x += (phair[i - 1].x - phair[i].x) * 0.45;
			phair[i].y += (phair[i - 1].y + 1 - phair[i].y) * 0.45;
		}

		// Sprite selection
		if (!onGround) pspr = 3;
		else if (Math.abs(pspdX) > 0.2) pspr = 1 + (Std.int(frames / 4) % 4);
		else pspr = 1;
	}

	function drawSprite(id:Int, dx:Int, dy:Int, flipX:Bool = false)
	{
		if (sheetBmp == null) return;
		var sx = (id % 16) * 8;
		var sy = Std.int(id / 16) * 8;
		if (!flipX)
		{
			screenBmp.copyPixels(sheetBmp, new Rectangle(sx, sy, 8, 8), new Point(dx, dy), null, null, true);
		}
		else
		{
			for (y in 0...8)
			{
				for (x in 0...8)
				{
					var c = sheetBmp.getPixel32(sx + (7 - x), sy + y);
					if ((c >>> 24) > 0 && dx + x >= 0 && dx + x < 128 && dy + y >= 0 && dy + y < 128)
						screenBmp.setPixel32(dx + x, dy + y, c);
				}
			}
		}
	}

	function render()
	{
		screenBmp.lock();
		screenBmp.fillRect(new Rectangle(0, 0, 128, 128), PAL[0]);

		// Snow particles
		for (p in particles)
		{
			p.x = (p.x + p.dx) % 128;
			p.y = (p.y + p.dy) % 128;
			screenBmp.fillRect(new Rectangle(p.x, p.y, 1 + p.s, 1 + p.s), PAL[p.c]);
		}

		if (!inTitle && gfxLoaded)
		{
			var offX = shake > 0 ? Std.int((Math.random() - 0.5) * 3) : 0;
			var offY = shake > 0 ? Std.int((Math.random() - 0.5) * 3) : 0;

			// Map tiles
			for (ty in 0...16)
			{
				for (tx in 0...16)
				{
					var t = mget(roomX * 16 + tx, roomY * 16 + ty);
					if (t > 0 && t != 1 && t != 18 && t != 22 && t != 23 && t != 26 && t != 28 && t != 118)
						drawSprite(t, tx * 8 + offX, ty * 8 + offY);
				}
			}

			// Entities
			for (e in entities)
			{
				if (!e.active) continue;
				drawSprite(e.spr, Std.int(e.x) + offX, Std.int(e.y) + offY);
			}

			// Player hair
			if (!pdead)
			{
				var hairCol = pdjump > 0 ? PAL[8] : PAL[12];
				for (i in 0...phair.length)
				{
					var sz = (i < 2) ? 4 : (i < 4 ? 3 : 2);
					screenBmp.fillRect(new Rectangle(phair[i].x + 2 + offX, phair[i].y + 1 + offY, sz, sz), hairCol);
				}
				drawSprite(pspr, Std.int(px) + offX, Std.int(py) + offY, pflipX);
			}
		}

		screenBmp.unlock();
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);

		var backPressed:Bool = FlxG.keys.justPressed.ESCAPE;
		#if android
		if (FlxG.android.justReleased.BACK || (virtualPad != null && virtualPad.buttonC.justPressed))
			backPressed = true;
		#end

		if (backPressed)
		{
			MusicBeatState.switchState(new options.OptionsState());
			return;
		}

		accum += elapsed;
		while (accum >= 1.0 / 30.0)
		{
			accum -= 1.0 / 30.0;
			stepGame();
		}
		render();
	}
}
