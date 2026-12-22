#include <metal_stdlib>
using namespace metal;

struct Uniforms {
    float4 viewport;    // width, height, seconds, scene (-1 desktop, -2 notch)
    float4 destination; // sprite x, y, width, height in drawable pixels
    float4 frames;      // current and next origin on the sheet
    float4 pose;        // source width, height, blend, tap age
    float4 effects;     // baseline, target size, asleep, shadow opacity
    float4 greeting;    // encounter symbol (0 = none), progress, reserved, reserved
};

vertex float4 cover(uint id [[vertex_id]]) {
    float2 corners[] = {float2(-1,-1), float2(3,-1), float2(-1,3)};
    return float4(corners[id], 0, 1);
}

float rand2(float2 p) {
    float3 p3 = fract(p.xyx * float3(.1031, .1030, .0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}
float ridge(float x, float seed) {
    float i = floor(x);
    return mix(rand2(float2(i,seed)), rand2(float2(i+1,seed)), fract(x));
}
float3 rgb(uint c) {
    return float3(c >> 16, (c >> 8) & 255, c & 255) / 255.0;
}

// A cluster of stepped horizontal cloud bands, drifting in whole pixels.
float cloud(float2 p, float time, float seed) {
    p.x += floor(time * .63) + seed * 23;
    float v = ridge(p.x*.024,seed) * 6 + ridge(p.x*.093, seed+1) * 3;
    float y = p.y - floor(v*.42);
    return step(0.0,y) * step(y,floor(v*.79)) * smoothstep(3.0,7.0,v);
}
float tree(float2 p, float height, float seed) {
    float rise = -p.y / height;
    if (rise < 0 || rise > 1) return 0;
    float branches = fract(rise * 4.5);
    float w = (.19 - .098*branches) * powr(max(.0, 1-rise), .68) * height;
    w += rand2(p + seed)*2.2 - .9;
    return step(abs(p.x), max(0.5,w));
}

// The menu scene is a 196 by 110 pixel landscape. The palette changes with
// the selected sky. The desktop pass skips this entire function.
float3 landscape(float2 p, float time, int palette) {
    bool night = palette == 1, day = palette == 2;
    float x = p.x, y = p.y;
    float3 top = rgb(night ? 0x0e153b : day ? 0x2367ac : 0x322965);
    float3 mid = rgb(night ? 0x363777 : day ? 0x67c7f0 : 0x9257ae);
    float3 horizon = rgb(night ? 0x8797db : day ? 0xfff6c5 : 0xffac70);
    float3 light = rgb(night ? 0xfffee6 : 0xfff5b8);
    float3 hill = rgb(night ? 0x495590 : day ? 0x72b6ae : 0xbd659e);
    float3 woods = rgb(night ? 0x252d61 : day ? 0x308682 : 0x513776);
    float3 deep = rgb(night ? 0x111738 : day ? 0x104959 : 0x221c46);

    float2 sun = float2(139,night ? 34 : day ? 33 : 46);
    float r = length(p - sun);
    float3 c = mix(top,mid, saturate(y/34));
    float3 warm = night || day ? mix(mid,horizon,.62) : rgb(0xf17e91);
    c = mix(c,warm,saturate((y-32)/16));
    c = mix(c,horizon,saturate((y-48)/11));
    c += (night ? float3(.16,.16,.25) : float3(.20,.135,.039)) * exp(-r*.051);
    if (!day && y < 45) {
        float2 tile = floor(p / 13.0);
        float h = rand2(tile + .87);
        float2 d = abs(p - tile*13 - floor(float2(h,rand2(tile))*11+1));
        float b = .57 + .4*sin(time*1.55+h*112);
        float spark = (d.x + d.y <= (h > .87 && b > .56 ? 1.0 : .0)) ? 1. : 0.;
        c = mix(c,light,spark * b * (h > .28 ? 1 : 0));
    }
    if (r < 17) c += (1 - floor(r/3)/6)*.1;
    if (r <= 9.4) c = mix(light, float3(1), .4);
    if (y < 57) {
        float cloudA = cloud(p-float2(0,25),time,3) + cloud(p-float2(0,39),time,7);
        float cloudB = cloud(p-float2(0,33),-time,6) + cloud(p-float2(0,49),-time,9);
        float3 tint = rgb(night ? 0x867acc : day ? 0xffffff : 0xffc29a);
        c = mix(c,tint,cloudA*(night ? .14 : .45));
        c = mix(c,tint,cloudB*(night ? .1 : .33));
    }
    float farY = 45 + ridge(x/25, 9)*16 + ridge(x/4,2)*2;
    if (y >= farY) c = mix(hill, horizon, (y-farY)/60);
    float nearY = 54 + ridge(x/23, 6)*14 + ridge(x/5,9)*3;
    if (y >= nearY) c = mix(woods,hill,.36);
    float edge = min(x,196-x);
    float forestY = 54 + edge*.265 + ridge(x/11,3)*4 - rand2(float2(x,5))*4;
    if (y >= forestY) c = woods;
    if (y >= 68) {
        // Lake. Discrete ripples catch light under the sun or moon.
        float z = (y-68)/24;
        float shift = floor(3*sin(y*12.7 + time*.92));
        float h = rand2(float2(floor((x+shift)/6),y));
        float shine = abs(x - sun.x + shift*1.6);
        c = mix(mix(horizon,woods,.47), woods, saturate(z));
        if (h>.8) c = mix(c,horizon,.29);
        if (shine < 6 + z*7 + h*6 && h>.31) c = mix(c,light,.25+h*.53);
        if (edge < 24 + (y-68)*2.1 + 4*sin(y)) c = mix(woods,deep,.34);
    }
    // Pines in three planes, with moonlit edges.
    if (edge < 60) {
        float i = floor((x+2)/7);
        float h = rand2(float2(i,9));
        float height = max(3.,28-edge*.4) * (.58 + h*.7);
        if (tree(p-float2(i*7+2,75 + h*6),height,5)) c = mix(woods,deep,.24);
        i = floor(x/14);
        h = rand2(float2(i,7));
        height = max(5.,54-edge*.95) * (.82+h*.43);
        if (tree(p-float2(i*14+7,89),height,11)) c = mix(deep,woods,.18);
        if (tree(p-float2(19,92),46,6) || tree(p-float2(177,94),58,3)) c = deep;
    }
    float bed = 84.5 - max(0.,34-edge)*.22 + 1.8*ridge(x/16,17);
    float grass = y - bed;
    float fleck = rand2(p);
    float tuft = rand2(float2(x,23));
    if (grass >= -3*tuft) {
        float3 blade = rgb(night ? 0x52809b : day ? 0xbed565 : 0xd5a251);
        float3 field = rgb(night ? 0x2e4963 : day ? 0x56a865 : 0x548065);
        float3 shade = rgb(night ? 0x1b2b4a : day ? 0x236050 : 0x244456);
        float t = grass + fleck*2 + 2*ridge(x/3,7);
        c = t < 2 ? blade : t < 7 ? field : t < 14 ? mix(field,shade,.5) : shade;
        if (fleck>.79 && rand2(floor(p/float2(4,2)))>.5) c = mix(c,blade,.65);
        if (fleck<.16) c = mix(c,deep,.3);
        if (grass > 15 - 6*tuft - max(0.,48-edge)*.19) c = mix(c,deep,.55);
        if (grass > 20 - 5*tuft - max(0.,48-edge)*.18) c = deep;
    }
    // Tiny pixel flowers and blinking fireflies.
    if (edge < 72 && y > 78) {
        float2 tile = floor(p/float2(9,7));
        float h = rand2(tile+6.0);
        float2 d = p - tile*float2(9,7) - floor(float2(h*6+1, rand2(tile)*4+1));
        if (y >= 86 && y < 102 && h > .5) {
            if (d.x == 0 && d.y > 0 && d.y < 4) c = rgb(0x83ac70);
            if (abs(d.x)+abs(d.y)<=1) c = h>.76 ? rgb(0xffca59) : rgb(0xe2b1ff);
            if (all(d == 0)) c = light;
        }
    }
    if (!day && y>51 && y<94) {
        float2 cell = floor(p/19);
        float h = rand2(cell);
        float2 d = p - cell*19 - floor(float2(h*13+3,10+3*sin(h*95+time*.78)));
        if (h > .4) c += rgb(0xffd978)*(.5+.47*sin(h*79+time*1.8))*exp(-length(d)*1.2);
    }
    return saturate(c);
}

float4 heart(float2 p) {
    constexpr uint bits[] = {0x66, 0xff, 0xff, 0xff, 0x7e, 0x3c, 0x18};
    int2 k = int2(floor(p + float2(4,3.5)));
    if (any(k<0) || k.x>=8 || k.y>=7 || !(bits[k.y] & (1u<<k.x))) return 0;
    return float4(rgb((k.x==1 && k.y==1) ? 0xffd3d7 : k.y>4 ? 0xe93660 : 0xff5574),1);
}

// Tiny 13×9 masks, ordered by GreetingReaction.Symbol. Reserve one extra
// pixel on all sides for a dark outline against both light and dark desktops.
constant ushort marks[4][9] = {
    { 0b0000011100000, 0b0100011100010, 0b0010011100100,
      0b0000011100000, 0b0000011100000, 0b0000001000000,
      0b0000000000000, 0b0000011100000, 0b0000011100000 },
    { 0b0001100011000, 0b0011110111100, 0b0111111111110,
      0b0111111111110, 0b0011111111100, 0b0001111111000,
      0b0000111110000, 0b0000011100000, 0b0000001000000 },
    { 0b0000011000000, 0b0000011100000, 0b0000011111000,
      0b0000011011100, 0b0000011001100, 0b0011111001100,
      0b0111111000000, 0b0111110000000, 0b0011100000000 },
    { 0b0000100000100, 0b0000100001110, 0b0001110000100,
      0b0011111000000, 0b1111111110000, 0b0011111000000,
      0b0001110000010, 0b0000100000111, 0b0000100000010 }
};

float4 greetingMark(float2 p, float2 head, float size, int symbol, float progress) {
    // Total height including the outline is 0.33 × size. Leave room above
    // the sprite for its hop and below the mark for a gentle upward drift.
    float pitch = max(1., size * .03);
    if (symbol == 3) head.x += sin(6.283185 * progress) * size * .052;
    float2 origin = round(head - float2(7.5,11) * pitch - float2(0,size * (.04 + .09*progress)));
    int2 k = int2(floor((p - origin) / pitch));
    if (any(k < 0) || k.x >= 15 || k.y >= 11) return 0;
    int x = k.x-1, y = k.y-1;
    uint bit = 1u << (14-k.x);
    constant ushort *rows = marks[symbol-1];
    uint row = (y >= 0 && y < 9) ? rows[y] << 1 : 0;
    uint tint;
    if (!(row & bit)) {
        uint edge = (row << 1) | (row >> 1);
        if (y > 0) edge |= rows[y-1] << 1;
        if (y < 8) edge |= rows[y+1] << 1;
        if (!(edge & bit)) return 0;
        tint = 0x251933;
    } else if (symbol == 1) {
        tint = x == 5 && y < 3 ? 0xfffbd4 : y >= 5 ? 0xffa62f : 0xffe43d;
    } else if (symbol == 2) {
        tint = (x == 3 && y == 1) || (x == 2 && y == 2) ? 0xffebe9 : y >= 6 ? 0xe92761 : 0xff587c;
    } else if (symbol == 3) {
        tint = (x == 5 && y < 3) || (x == 2 && y == 6) ? 0xe8ffff : y >= 7 ? 0x259eea : 0x52e6ff;
    } else {
        bool glint = x >= 9 ? (y <= 2) == (progress < .45) : abs(x-4) + abs(y-4) <= 1;
        tint = glint ? 0xfffeed : y >= 5 ? 0xffa624 : 0xffd34e;
    }
    float opacity = smoothstep(.0,.09,progress) * (1 - smoothstep(.72,1.,progress));
    return float4(rgb(tint),1) * opacity;
}

fragment float4 composite(float4 vertexPosition [[position]],
                          constant Uniforms &u [[buffer(0)]],
                          constant float &skyTime [[buffer(1)]],
                          texture2d<float> sheet [[texture(0)]]) {
    float2 p = vertexPosition.xy;
    float2 size = u.viewport.xy;
    float t = u.viewport.z;
    bool notch = u.viewport.w == -2;
    float4 color = 0;
    if (u.viewport.w >= 0) {
        float2 pixel = floor(p / size * float2(196,110));
        color = float4(landscape(pixel,skyTime,int(u.viewport.w)),1);
    }
    float centerX = u.destination.x + u.destination.z*.5;
    float2 shadow = (p - float2(centerX, u.effects.x)) / float2(u.destination.z*.48, u.effects.y*.059);
    float shade = (1-smoothstep(.25,1.13,length(shadow))) * u.effects.w;
    color = float4(.028,.016,.083,1)*shade + color*(1-shade);
    float2 uv = (p - u.destination.xy) / u.destination.zw;
    // A one-texel edge keeps dark sprites readable on the black camera strip.
    if (notch && all(uv > -1.0 / u.pose.xy) && all(uv < 1 + 1.0 / u.pose.xy)) {
        constexpr int2 edges[] = {int2(1,0), int2(-1,0), int2(0,1), int2(0,-1)};
        int2 texel = int2(floor(uv*u.pose.xy));
        float edge = 0;
        for (int i=0; i<4; ++i) {
            int2 n = texel + edges[i];
            if (all(n>=0) && all(n<int2(u.pose.xy))) {
                edge = max(edge,mix(sheet.read(uint2(n)+uint2(u.frames.xy)).a,
                                    sheet.read(uint2(n)+uint2(u.frames.zw)).a,u.pose.z));
            }
        }
        color = mix(color, float4(.86,.9,1,1), edge * .48);
    }
    if (all(uv>=0) && all(uv<1)) {
        uint2 texel = uint2(uv*u.pose.xy);
        float4 a = sheet.read(uint2(u.frames.xy)+texel);
        float4 b = sheet.read(uint2(u.frames.zw)+texel);
        float4 sprite = mix(a,b,u.pose.z);
        color = sprite + color*(1-sprite.a);
    }
    float age = u.pose.w;
    if (age>=0 && age<1.05) {
        float2 center = float2(centerX + .06*u.effects.y*sin(age*6), u.destination.y - (.08 + age*.22)*u.effects.y);
        if (notch) center = float2(size.x*.83, u.effects.x - u.effects.y*(.76+.13*age));
        float2 d = (p-center) / max(1.,u.effects.y*.029);
        float4 fx = heart(d) * (1-smoothstep(.63,1.04,age));
        color = fx + color*(1-fx.a);
    } else if (u.greeting.x > 0) {
        float4 fx = greetingMark(p, float2(centerX,u.destination.y), u.effects.y,
                                 int(u.greeting.x), u.greeting.y);
        color = fx + color*(1-fx.a);
    } else if (u.effects.z > 0) {
        float phase = fract(t*.55);
        float2 center = float2(centerX+u.destination.z*.34, u.destination.y-(.04+.17*phase)*u.effects.y);
        if (notch) center = float2(size.x*.83, u.effects.x - u.effects.y*(.76+.13*phase));
        float2 d = floor((p-center) / max(1.,u.effects.y*.018)) + 2;
        if (all(d>=0) && all(d<5) && (d.y==0 || d.y==4 || d.x+d.y==4)) {
            color = mix(color, float4(.82,.89,1,1), sin(phase*3.14159));
        }
    }
    return color;
}
