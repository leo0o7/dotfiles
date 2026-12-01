import {
  alt,
  altCtrl,
  altShift,
  createNormalMapping as mapNormal,
  createYabaiMapping as map,
  useVIM,
} from "./functions";

const KEYMAPS = [];

useVIM(alt, "window --focus", KEYMAPS);
map(altShift("m"), "window --toggle zoom-fullscreen", KEYMAPS);
map(altShift("b"), "space --balance", KEYMAPS);
useVIM(altShift, "window --swap", KEYMAPS);
useVIM(altCtrl, "window --warp", KEYMAPS);
for (let i = 0; i < 10; i++) {
  map(altCtrl(i.toString()), `window --space ${i} --focus`, KEYMAPS);
}
mapNormal(altCtrl("q"), "yabai --stop-service", KEYMAPS);
mapNormal(altCtrl("s"), "yabai --start-service", KEYMAPS);
mapNormal(altCtrl("r"), "yabai --restart-service", KEYMAPS);
mapNormal(alt("="), "yabai -m space --equalize", KEYMAPS);

export default KEYMAPS;
