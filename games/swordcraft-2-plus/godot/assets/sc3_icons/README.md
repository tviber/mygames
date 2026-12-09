# SC3 icon assets

These 32×32 RGBA files are copied from the archived project database assets in
`archive/godot-prototype/assets`. They provide complete, readable pixel icons
for every ported catalog row in the host UI. The current repository does not
contain extraction evidence that maps each image to a SC3 menu atlas offset.
Do not describe them as direct SC3 menu-atlas rips.

Current coverage:

- `weapons/sc3_w000.png` … `sc3_w239.png`: 240 weapon images.
- `materials/sc3_mat_00.png` … `sc3_mat_47.png`: 48 enhancement materials.
- `ores/sc3_ore_00.png` … `sc3_ore_39.png`: 40 ores.
- `items/sc3_item_00.png` … `sc3_item_49.png`: 50 consumable/item images.
- `accessories/sc3_acc_00.png` … `sc3_acc_47.png`: 48 accessory images.

The forge uses weapon, material, and ore images. The item collection uses all
held consumable and accessory rows. Copying these presentation assets does not
replace or recolor the native SC2 shop or bag atlas.
