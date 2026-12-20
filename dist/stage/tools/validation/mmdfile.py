"""Pure-Python PMX / VMD readers (no Blender, no third-party dependency).

These parsers exist so that the pipeline can verify an asset *before* it is
opened in Blender, and so that the test suite can run on any machine / CI
runner without Blender installed.

They only extract what the PrincessAR pipeline actually needs:
  * PMX: model name, counts, textures, materials, bones (name / parent / flags)
  * VMD: signature, model name, bone tracks (name, frames), morph tracks
Nothing here interprets geometry; Blender/MMD Tools remains the authority for
rendering-level correctness.
"""

from __future__ import annotations

import struct
from dataclasses import dataclass, field

PMX_MAGIC = b"PMX "
VMD_MAGIC_PREFIX = b"Vocaloid Motion Data"

# PMX bone flags we care about
BONE_IK = 0x0020
BONE_LINK_ROTATE = 0x0100
BONE_LINK_MOVE = 0x0200
BONE_FIXED_AXIS = 0x0400
BONE_LOCAL_AXIS = 0x0800
BONE_EXTERNAL = 0x2000


class ParseError(Exception):
    pass


class _Reader:
    def __init__(self, data: bytes):
        self.data = data
        self.pos = 0

    def take(self, n: int) -> bytes:
        if self.pos + n > len(self.data):
            raise ParseError(f"unexpected end of file at offset {self.pos} (+{n})")
        chunk = self.data[self.pos:self.pos + n]
        self.pos += n
        return chunk

    def u8(self) -> int:
        return struct.unpack("<B", self.take(1))[0]

    def i32(self) -> int:
        return struct.unpack("<i", self.take(4))[0]

    def u32(self) -> int:
        return struct.unpack("<I", self.take(4))[0]

    def f32(self) -> float:
        return struct.unpack("<f", self.take(4))[0]

    def vec(self, n: int) -> tuple:
        return struct.unpack("<" + "f" * n, self.take(4 * n))

    def sindex(self, size: int) -> int:
        """Signed PMX index (1/2/4 bytes); -1 means 'no such element'."""
        if size == 1:
            return struct.unpack("<b", self.take(1))[0]
        if size == 2:
            return struct.unpack("<h", self.take(2))[0]
        return struct.unpack("<i", self.take(4))[0]


def _index_size_to_bytes(size_flag: int) -> int:
    """PMX encodes index width as 1/2/4 which already equals the byte count."""
    if size_flag not in (1, 2, 4):
        raise ParseError(f"unsupported index size flag {size_flag}")
    return size_flag


def _read_index(reader: _Reader, byte_count: int) -> int:
    """PMX stores bone/vertex indices as signed little-endian, -1 == none."""
    raw = reader.take(byte_count)
    return int.from_bytes(raw, "little", signed=True)


@dataclass
class PmxBone:
    index: int
    name: str
    name_en: str
    position: tuple
    parent_index: int
    flags: int
    is_ik: bool = False


@dataclass
class PmxModel:
    version: float = 0.0
    reserved_byte: int = 8
    encoding: int = 0
    name: str = ""
    name_en: str = ""
    comment: str = ""
    vertex_count: int = 0
    face_index_count: int = 0
    triangle_count: int = 0
    textures: list = field(default_factory=list)
    materials: list = field(default_factory=list)
    bones: list = field(default_factory=list)
    morph_count: int = 0
    source_path: str = ""

    @property
    def bone_names(self) -> list:
        return [b.name for b in self.bones]


def _decode_pmx_text(reader: _Reader, encoding: int) -> str:
    raw_len = reader.i32()
    if raw_len < 0:
        raise ParseError(f"negative text length {raw_len}")
    raw = reader.take(raw_len)
    if encoding == 0:
        return raw.decode("utf-16-le", errors="replace")
    return raw.decode("utf-8", errors="replace")


def read_pmx(path: str) -> PmxModel:
    with open(path, "rb") as fh:
        data = fh.read()
    model = PmxModel()
    model.source_path = path
    r = _Reader(data)

    if r.take(4) != PMX_MAGIC:
        raise ParseError("not a PMX file (bad magic)")
    model.version = r.f32()

    # MMD writes a constant 0x08 byte here (a reserved/alignment field).  Files
    # written by some editors omit it, so the value is recorded rather than
    # enforced; a mismatch is only noted, never fatal.
    model.reserved_byte = r.u8()

    model.encoding = r.u8()
    additional_uv = r.u8()
    vertex_index_size = _index_size_to_bytes(r.u8())
    texture_index_size = _index_size_to_bytes(r.u8())
    material_index_size = _index_size_to_bytes(r.u8())
    bone_index_size = _index_size_to_bytes(r.u8())
    morph_index_size = _index_size_to_bytes(r.u8())
    _rigid_index_size = _index_size_to_bytes(r.u8())

    model.name = _decode_pmx_text(r, model.encoding)
    model.name_en = _decode_pmx_text(r, model.encoding)
    model.comment = _decode_pmx_text(r, model.encoding)
    _ = _decode_pmx_text(r, model.encoding)

    # ---- vertices -----------------------------------------------------
    model.vertex_count = r.i32()
    if model.vertex_count < 0:
        raise ParseError("negative vertex count")
    for _i in range(model.vertex_count):
        r.vec(3)      # position
        r.vec(3)      # normal
        r.vec(2)      # uv
        if additional_uv:
            r.vec(4 * additional_uv)
        weight_type = r.u8()
        if weight_type == 0:      # BDEF1
            r.take(bone_index_size)
        elif weight_type == 1:    # BDEF2
            r.take(bone_index_size * 2 + 4)
        elif weight_type == 2:    # BDEF4
            r.take(bone_index_size * 4 + 16)
        elif weight_type == 3:    # SDEF
            r.take(bone_index_size * 2 + 4 + 12 * 3)
        elif weight_type == 4:    # QDEF
            r.take(bone_index_size * 4 + 16)
        else:
            raise ParseError(f"unknown vertex weight type {weight_type}")
        r.f32()                   # edge scale

    # ---- faces --------------------------------------------------------
    model.face_index_count = r.i32()
    if model.face_index_count < 0:
        raise ParseError("negative face index count")
    model.triangle_count = model.face_index_count // 3
    r.take(model.face_index_count * vertex_index_size)

    # ---- textures -----------------------------------------------------
    tex_count = r.i32()
    for _i in range(max(0, tex_count)):
        model.textures.append(_decode_pmx_text(r, model.encoding))

    # ---- materials ----------------------------------------------------
    mat_count = r.i32()
    for _i in range(max(0, mat_count)):
        name = _decode_pmx_text(r, model.encoding)
        name_en = _decode_pmx_text(r, model.encoding)
        diffuse = r.vec(4)     # RGBA, alpha is the material's base transparency
        specular = r.vec(3)
        specular_coef = r.f32()
        ambient = r.vec(3)
        draw_flags = r.u8()
        edge_color = r.vec(4)
        edge_size = r.f32()
        texture_index = r.sindex(texture_index_size)
        r.take(texture_index_size)   # sphere texture index
        sphere_mode = r.u8()
        toon_flag = r.u8()
        if toon_flag == 0:
            r.take(texture_index_size)
        memo = _decode_pmx_text(r, model.encoding)
        surface_count = r.i32()
        model.materials.append({
            "name": name,
            "name_en": name_en,
            "memo": memo,
            "surface_index_count": surface_count,
            # Kept so a missing-texture fallback can reproduce the author's
            # colour intent instead of inventing arbitrary colours.
            "diffuse": [round(v, 4) for v in diffuse],
            "specular": [round(v, 4) for v in specular],
            "specular_coef": round(specular_coef, 4),
            "ambient": [round(v, 4) for v in ambient],
            "draw_flags": draw_flags,
            "edge_color": [round(v, 4) for v in edge_color],
            "edge_size": round(edge_size, 4),
            "texture_index": texture_index,
            "sphere_mode": sphere_mode,
            "texture_path": (model.textures[texture_index]
                             if 0 <= texture_index < len(model.textures) else None),
        })

    # ---- bones --------------------------------------------------------
    bone_count = r.i32()
    for i in range(max(0, bone_count)):
        name = _decode_pmx_text(r, model.encoding)
        name_en = _decode_pmx_text(r, model.encoding)
        position = r.vec(3)
        parent = _read_index(r, bone_index_size)
        _layer = r.i32()
        flags = struct.unpack("<H", r.take(2))[0]

        if flags & 0x0001:            # tail is a bone index
            r.take(bone_index_size)
        else:
            r.vec(3)
        if flags & BONE_LINK_ROTATE:
            r.take(bone_index_size + 4)
        if flags & BONE_LINK_MOVE:
            r.take(bone_index_size + 4)
        if flags & BONE_FIXED_AXIS:
            r.vec(3)
        if flags & BONE_LOCAL_AXIS:
            r.vec(3)
            r.vec(3)
        if flags & BONE_EXTERNAL:
            r.i32()
        is_ik = bool(flags & BONE_IK)
        if is_ik:
            r.take(bone_index_size)   # ik target
            _loop = r.i32()
            r.f32()                   # limit angle
            link_count = r.i32()
            for _l in range(max(0, link_count)):
                r.take(bone_index_size)
                has_limit = r.u8()
                if has_limit == 1:
                    r.vec(3)
                    r.vec(3)

        model.bones.append(PmxBone(
            index=i, name=name, name_en=name_en, position=position,
            parent_index=parent, flags=flags, is_ik=is_ik,
        ))

    model.morph_count = r.i32()
    return model


@dataclass
class VmdTrack:
    name: str
    frame_count: int = 0
    first_frame: int = 0
    last_frame: int = 0


@dataclass
class VmdMotion:
    signature: str = ""
    model_name: str = ""
    bone_tracks: list = field(default_factory=list)
    morph_tracks: list = field(default_factory=list)
    camera_count: int = 0
    light_count: int = 0
    self_shadow_count: int = 0
    ik_count: int = 0

    @property
    def bone_names(self) -> list:
        return [t.name for t in self.bone_tracks]

    @property
    def total_bone_keyframes(self) -> int:
        return sum(t.frame_count for t in self.bone_tracks)

    @property
    def frame_range(self) -> tuple:
        if not self.bone_tracks and not self.morph_tracks:
            return (0, 0)
        firsts = [t.first_frame for t in self.bone_tracks + self.morph_tracks]
        lasts = [t.last_frame for t in self.bone_tracks + self.morph_tracks]
        return (min(firsts), max(lasts))

    @property
    def duration_seconds(self) -> float:
        lo, hi = self.frame_range
        return round((hi - lo) / 30.0, 3)

    def match_rate(self, model_bone_names) -> dict:
        """Share of the motion's bone tracks that exist on a given model."""
        target = set(model_bone_names)
        names = self.bone_names
        matched = [n for n in names if n in target]
        missing = [n for n in names if n not in target]
        return {
            "motion_bones": len(names),
            "matched": len(matched),
            "missing": missing,
            "match_rate": round(len(matched) / len(names), 4) if names else 0.0,
        }


def _decode_sjis(raw: bytes) -> str:
    text = raw.decode("cp932", errors="replace")
    return text.replace("\x00", "").strip()


def read_vmd(path: str) -> VmdMotion:
    with open(path, "rb") as fh:
        data = fh.read()
    r = _Reader(data)
    raw_sig = r.take(30)
    if not raw_sig.startswith(VMD_MAGIC_PREFIX):
        raise ParseError("not a VMD file (bad signature)")
    motion = VmdMotion(signature=raw_sig.split(b"\x00")[0].decode("ascii", "replace"))
    motion.model_name = _decode_sjis(r.take(20))

    counts = {}
    frame_count = r.i32()
    tracks = {}
    for _i in range(max(0, frame_count)):
        raw_name = r.take(15)
        name = _decode_sjis(raw_name)
        frame = r.u32()
        r.vec(3)               # position
        r.vec(4)               # rotation quaternion
        r.take(64)             # interpolation
        track = tracks.get(name)
        if track is None:
            track = VmdTrack(name=name, first_frame=frame, last_frame=frame)
            tracks[name] = track
        track.frame_count += 1
        track.first_frame = min(track.first_frame, frame)
        track.last_frame = max(track.last_frame, frame)
    motion.bone_tracks = list(tracks.values())
    counts["bone_records"] = frame_count

    morph_count = r.i32()
    morph_tracks = {}
    for _i in range(max(0, morph_count)):
        name = _decode_sjis(r.take(15))
        frame = r.u32()
        r.f32()
        track = morph_tracks.get(name)
        if track is None:
            track = VmdTrack(name=name, first_frame=frame, last_frame=frame)
            morph_tracks[name] = track
        track.frame_count += 1
        track.first_frame = min(track.first_frame, frame)
        track.last_frame = max(track.last_frame, frame)
    motion.morph_tracks = list(morph_tracks.values())

    # Optional trailing sections (older VMDs may stop early).
    for attr in ("camera_count", "light_count", "self_shadow_count", "ik_count"):
        if r.pos + 4 > len(data):
            break
        value = r.i32()
        setattr(motion, attr, value)
        if attr == "camera_count":
            r.take(max(0, value) * 61)
        elif attr == "light_count":
            r.take(max(0, value) * 28)
        elif attr == "self_shadow_count":
            r.take(max(0, value) * 9)
        elif attr == "ik_count":
            for _i in range(max(0, value)):
                if r.pos + 21 > len(data):
                    break
                r.take(20)
                enable = r.u8()
                if enable:
                    ik_count_entries = r.i32()
                    for _j in range(max(0, ik_count_entries)):
                        r.take(21)
    return motion


def summarize_pmx(model: PmxModel) -> dict:
    import os

    base_dir = os.path.dirname(os.path.abspath(model.source_path))
    resolved = []
    missing = []
    for texture in model.textures:
        # PMX texture paths are relative to the PMX file, sometimes with
        # Windows separators even on other platforms.
        rel = texture.replace("\\", os.sep)
        abs_path = rel if os.path.isabs(rel) else os.path.join(base_dir, rel)
        resolved.append({"texture": texture, "absolute_path": abs_path,
                         "exists": os.path.isfile(abs_path)})
        if not os.path.isfile(abs_path):
            missing.append(texture)

    return {
        "format": "PMX",
        "version": model.version,
        "header_reserved_byte": model.reserved_byte,
        "name": model.name,
        "name_en": model.name_en,
        "vertex_count": model.vertex_count,
        "triangle_count": model.triangle_count,
        "material_count": len(model.materials),
        "bone_count": len(model.bones),
        "ik_bone_count": sum(1 for b in model.bones if b.is_ik),
        "texture_count": len(model.textures),
        "textures_resolved": resolved,
        "textures_missing": missing,
        "morph_count": model.morph_count,
        "bone_names": model.bone_names,
    }


def summarize_vmd(motion: VmdMotion) -> dict:
    lo, hi = motion.frame_range
    return {
        "format": "VMD",
        "signature": motion.signature,
        "model_name": motion.model_name,
        "bone_track_count": len(motion.bone_tracks),
        "morph_track_count": len(motion.morph_tracks),
        "total_bone_keyframes": motion.total_bone_keyframes,
        "first_frame": lo,
        "last_frame": hi,
        "duration_seconds_at_30fps": motion.duration_seconds,
        "bone_names": motion.bone_names,
        "morph_names": [t.name for t in motion.morph_tracks],
    }
