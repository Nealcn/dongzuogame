#!/usr/bin/env python3
"""把 Quaternius UAL1 (CC0) 动捕片段离线重定向到 AvatarSample_A VRM 骨骼。
方法: 逐骨骼全局旋转差 delta = src_global * inverse(src_rest_global),
target_global = delta * target_rest_global, 再换算 target 局部旋转。
输出 assets/anim_clips.json: {clip: {duration, loop, frames:[{t, hips:[x,y,z]偏移, bones:{std:[x,y,z,w]}}]}}
用法: retarget_ual.py <UAL1_Standard.glb> <AvatarSample_A.vrm> <out.json>
"""
import json, struct, sys, math

def load_glb(path):
    d = open(path, "rb").read()
    ln = struct.unpack("<I", d[12:16])[0]
    g = json.loads(d[20:20+ln])
    off = 20 + ln
    bln = struct.unpack("<I", d[off:off+4])[0]
    buf = d[off+8:off+8+bln]
    return g, buf

# --- quaternion (x,y,z,w) ---
def qmul(a, b):
    ax, ay, az, aw = a; bx, by, bz, bw = b
    return (aw*bx+ax*bw+ay*bz-az*by, aw*by-ax*bz+ay*bw+az*bx,
            aw*bz+ax*by-ay*bx+az*bw, aw*bw-ax*bx-ay*by-az*bz)
def qinv(q):
    n = sum(v*v for v in q)
    return (-q[0]/n, -q[1]/n, -q[2]/n, q[3]/n)
def qrot(q, v):
    r = qmul(qmul(q, (v[0], v[1], v[2], 0.0)), qinv(q))
    return r[:3]
def qslerp(a, b, t):
    dot = sum(x*y for x, y in zip(a, b))
    if dot < 0:
        b = tuple(-v for v in b); dot = -dot
    if dot > 0.9995:
        r = tuple(a[i] + t*(b[i]-a[i]) for i in range(4))
        n = math.sqrt(sum(v*v for v in r))
        return tuple(v/n for v in r)
    th = math.acos(dot); s = math.sin(th)
    return tuple((math.sin((1-t)*th)*a[i] + math.sin(t*th)*b[i])/s for i in range(4))

class Gltf:
    def __init__(self, path):
        self.g, self.buf = load_glb(path)
        self.names = {n.get("name"): i for i, n in enumerate(self.g["nodes"])}
        self.parent = {}
        for i, n in enumerate(self.g["nodes"]):
            for c in n.get("children", []):
                self.parent[c] = i
    def accessor(self, idx):
        acc = self.g["accessors"][idx]
        bv = self.g["bufferViews"][acc["bufferView"]]
        comp = {5126: ("f", 4), 5123: ("H", 2), 5125: ("I", 4)}[acc["componentType"]]
        ncomp = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[acc["type"]]
        stride = bv.get("byteStride", comp[1]*ncomp)
        base = bv.get("byteOffset", 0) + acc.get("byteOffset", 0)
        out = []
        for i in range(acc["count"]):
            vals = struct.unpack_from("<" + comp[0]*ncomp, self.buf, base + i*stride)
            out.append(vals[0] if ncomp == 1 else vals)
        return out
    def rest_local(self, i):
        n = self.g["nodes"][i]
        return (tuple(n.get("translation", (0, 0, 0))),
                tuple(n.get("rotation", (0, 0, 0, 1))))
    def chain(self, i):
        out = []
        while i is not None:
            out.append(i); i = self.parent.get(i)
        return list(reversed(out))
    def global_rest(self, i):
        pos, rot = (0.0, 0.0, 0.0), (0.0, 0.0, 0.0, 1.0)
        for j in self.chain(i):
            t, r = self.rest_local(j)
            rt = qrot(rot, t)
            pos = tuple(pos[k] + rt[k] for k in range(3))
            rot = qmul(rot, r)
        return pos, rot

MAP = {  # UAL 骨骼 -> 标准骨骼
    "pelvis": "hips", "spine_01": "spine", "spine_02": "chest",
    "spine_03": "upperChest", "neck_01": "neck", "Head": "head",
    "clavicle_l": "leftShoulder", "clavicle_r": "rightShoulder",
    "upperarm_l": "leftUpperArm", "upperarm_r": "rightUpperArm",
    "lowerarm_l": "leftLowerArm", "lowerarm_r": "rightLowerArm",
    "hand_l": "leftHand", "hand_r": "rightHand",
    "thigh_l": "leftUpperLeg", "thigh_r": "rightUpperLeg",
    "calf_l": "leftLowerLeg", "calf_r": "rightLowerLeg",
    "foot_l": "leftFoot", "foot_r": "rightFoot",
    "ball_l": "leftToes", "ball_r": "rightToes",
}
# 标准骨骼父级（目标 VRM 层级中最近的已映射祖先）
STD_PARENT = {
    "hips": None, "spine": "hips", "chest": "spine", "upperChest": "chest",
    "neck": "upperChest", "head": "neck",
    "leftShoulder": "upperChest", "rightShoulder": "upperChest",
    "leftUpperArm": "leftShoulder", "rightUpperArm": "rightShoulder",
    "leftLowerArm": "leftUpperArm", "rightLowerArm": "rightUpperArm",
    "leftHand": "leftLowerArm", "rightHand": "rightLowerArm",
    "leftUpperLeg": "hips", "rightUpperLeg": "hips",
    "leftLowerLeg": "leftUpperLeg", "rightLowerLeg": "rightUpperLeg",
    "leftFoot": "leftLowerLeg", "rightFoot": "rightLowerLeg",
    "leftToes": "leftFoot", "rightToes": "rightFoot",
}
CLIPS = {  # 输出名: (源片段列表拼接, 是否循环)
    "run": (["Sprint_Loop"], True),
    "jog": (["Jog_Fwd_Loop"], True),
    "jump": ([("Jump_Start", 0.75, 1.333), ("Jump_Loop", 0.4, 1.0), ("Jump_Land", 0.0, 0.65)], False),
    "crouch": (["Crouch_Idle_Loop"], True),
    "punch": (["Punch_Cross"], False),
    "idle": (["Idle_Loop"], True),
}
FPS = 30.0

def sample_channel(times, values, t, is_rot):
    if t <= times[0]:
        return values[0]
    if t >= times[-1]:
        return values[-1]
    lo, hi = 0, len(times)-1
    while hi - lo > 1:
        mid = (lo+hi)//2
        if times[mid] <= t: lo = mid
        else: hi = mid
    f = (t - times[lo]) / max(1e-6, times[hi]-times[lo])
    if is_rot:
        return qslerp(values[lo], values[hi], f)
    return tuple(values[lo][k] + f*(values[hi][k]-values[lo][k]) for k in range(3))

def main():
    src = Gltf(sys.argv[1]); tgt = Gltf(sys.argv[2])
    # 目标骨骼节点
    hb = {b["bone"]: b["node"] for b in
          tgt.g["extensions"]["VRM"]["humanoid"]["humanBones"]}
    tgt_rest_global = {}
    for std in STD_PARENT:
        tgt_rest_global[std] = tgt.global_rest(hb[std])
    # 腿长比（髋高）用于髋部位移缩放
    src_hips_pos, _ = src.global_rest(src.names["pelvis"])
    tgt_hips_pos, _ = tgt_rest_global["hips"]
    scale = tgt_hips_pos[1] / src_hips_pos[1]
    print("hips height src/tgt/scale", src_hips_pos, tgt_hips_pos, round(scale, 3))
    anims = {a["name"]: a for a in src.g["animations"]}
    # 源 rest 参考 = A_TPose 首帧（节点 rest 与动画 T-pose 不一致时以动画为准）
    tp = anims["A_TPose"]; tp_chans = {}
    for ch in tp["channels"]:
        sm = tp["samplers"][ch["sampler"]]
        tp_chans[(ch["target"]["node"], ch["target"]["path"])] = (
            src.accessor(sm["input"]), src.accessor(sm["output"]))
    src_tpose_global = {}
    def tp_global(node):
        if node in src_tpose_global:
            return src_tpose_global[node]
        rt, rr = src.rest_local(node)
        if (node, "translation") in tp_chans:
            rt = sample_channel(*tp_chans[(node, "translation")], 0.0, False)
        if (node, "rotation") in tp_chans:
            rr = sample_channel(*tp_chans[(node, "rotation")], 0.0, True)
        par = src.parent.get(node)
        if par is None:
            res = (rt, rr)
        else:
            pp, pr = tp_global(par)
            rp = qrot(pr, rt)
            res = (tuple(pp[k]+rp[k] for k in range(3)), qmul(pr, rr))
        src_tpose_global[node] = res
        return res
    src_hips_pos = tp_global(src.names["pelvis"])[0]
    out = {}
    for clip_name, (parts, loop) in CLIPS.items():
        # 拼接片段: 每段 (channels, duration, offset)
        segs = []; offset = 0.0
        for part in parts:
            t0, t1 = 0.0, None
            if isinstance(part, tuple):
                part, t0, t1 = part
            a = anims[part]
            chans = {}
            dur = 0.0
            for ch in a["channels"]:
                s = a["samplers"][ch["sampler"]]
                times = src.accessor(s["input"])
                vals = src.accessor(s["output"])
                dur = max(dur, times[-1])
                chans[(ch["target"]["node"], ch["target"]["path"])] = (times, vals)
            if t1 is None: t1 = dur
            segs.append((chans, t1-t0, offset, t0)); offset += t1-t0
        total = offset
        frames = []
        nframes = max(2, int(total * FPS) + 1)
        for fi in range(nframes):
            t = min(fi / FPS, total)
            chans, dur, off, t0 = segs[-1]
            for c, d, o, tt in segs:
                if t <= o + d + 1e-6:
                    chans, dur, off, t0 = c, d, o, tt; break
            lt = t0 + min(t - off, dur)
            # 源全局姿态（只算映射骨骼的祖先链）
            src_global = {}
            def src_global_of(node):
                if node in src_global:
                    return src_global[node]
                rt, rr = src.rest_local(node)
                if (node, "translation") in chans:
                    rt = sample_channel(*chans[(node, "translation")], lt, False)
                if (node, "rotation") in chans:
                    rr = sample_channel(*chans[(node, "rotation")], lt, True)
                p = src.parent.get(node)
                if p is None:
                    res = (rt, rr)
                else:
                    pp, pr = src_global_of(p)
                    rp = qrot(pr, rt)
                    res = (tuple(pp[k]+rp[k] for k in range(3)), qmul(pr, rr))
                src_global[node] = res
                return res
            tgt_global_rot = {}
            bones = {}
            for src_name, std in MAP.items():
                node = src.names[src_name]
                _, srot = src_global_of(node)
                _, srest = tp_global(node)
                delta = qmul(srot, qinv(srest))
                grot = qmul(delta, tgt_rest_global[std][1])
                tgt_global_rot[std] = grot
            for std in STD_PARENT:
                parent = STD_PARENT[std]
                if parent is None:
                    # hips 局部 = 全局（父 Root 为恒等）
                    local = tgt_global_rot[std]
                else:
                    local = qmul(qinv(tgt_global_rot[parent]), tgt_global_rot[std])
                # 输出相对 rest 的增量旋转（Godot 骨骼 rest 基与 glTF 不同，
                # 运行时以 rest.basis * delta 应用）；Ry(180) 镜像共轭
                _, trest_local = tgt.rest_local(hb[std])
                delta_local = qmul(qinv(trest_local), local)
                # Godot VRM 骨骼空间与 glTF 差 Rx(180) 共轭（实测标定）
                bones[std] = [round(delta_local[0],5), round(-delta_local[1],5),
                              round(-delta_local[2],5), round(delta_local[3],5)]
            # 髋部位移
            spos, _ = src_global_of(src.names["pelvis"])
            hips_off = [round(-(spos[0]-src_hips_pos[0])*scale,4), round((spos[1]-src_hips_pos[1])*scale,4), round(-(spos[2]-src_hips_pos[2])*scale,4)]
            frames.append({"t": round(t, 3), "hips": hips_off, "bones": bones})
        out[clip_name] = {"duration": round(total, 3), "loop": loop,
                          "source": "+".join(str(x) for x in parts), "frames": frames}
        print(clip_name, parts, "dur", round(total, 2), "frames", nframes)
    json.dump(out, open(sys.argv[3], "w"))
    print("wrote", sys.argv[3])

if __name__ == "__main__":
    main()
