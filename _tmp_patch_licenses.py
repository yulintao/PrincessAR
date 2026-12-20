import json, os

root = r"C:\Users\yulintao\Doubao\chats\2026-12-20\new-chat-1\PrincessAR"
plan = {
    "cc0_helltaker_dance.json": ["assets/source/motions/CC0_HelltakerLike_DiSK_v1.5.zip"],
    "cc0_helltaker_package_docs.json": [
        "assets/source/motions/Helltaker_CC0/sample.mp4",
        "assets/source/motions/Helltaker_CC0/グルーブボーン追加マニュアル_How_to_Add_a_Groove_Bone/グルーブボーン必須_Groove_Bone_Required.mp4",
    ],
    "internal_humanoid_placeholder.json": ["assets/export/samples/humanoid_dance.usdz"],
}
reason = (
    "Original package / reference video / build output kept out of git on purpose: large or "
    "reproducible. Absence in a fresh clone or CI checkout is expected, not an error."
)
for name, paths in plan.items():
    p = os.path.join(root, "assets", "licenses", name)
    d = json.load(open(p, encoding="utf-8"))
    d["local_only"] = paths
    d["local_only_reason"] = reason
    with open(p, "w", encoding="utf-8") as fh:
        json.dump(d, fh, ensure_ascii=False, indent=2)
        fh.write("\n")
    print("updated", name, len(paths))
