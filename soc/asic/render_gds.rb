# Render the final GDS to PNG with SKY130 layer colours (KLayout batch mode).
# Full chip:
#   klayout -z -nc -r soc/asic/render_gds.rb -rd gds=<file.gds> -rd out=<file.png> -rd w=3000 -rd h=3000
# Zoomed corner (pass zoom=1):
#   klayout -z -nc -r soc/asic/render_gds.rb -rd gds=<file.gds> -rd out=<file.png> -rd w=2400 -rd h=2400 -rd zoom=1
app = RBA::Application.instance
mw = app.main_window
mw.load_layout($gds, 0)
lv = mw.current_view
lyp = ENV["SKY130_LYP"] || "/workspace/asic_tools/pdk/sky130A/libs.tech/klayout/tech/sky130A.lyp"
lv.load_layer_props(lyp)
lv.max_hier
lv.zoom_fit
if defined?($zoom) && $zoom.to_s == "1"
  box = lv.box
  cx = box.center.x
  cy = box.center.y
  hw = box.width * 0.16
  hh = box.height * 0.16
  lv.zoom_box(RBA::DBox.new(cx - hw, cy - hh, cx + hw, cy + hh))
end
lv.save_image($out, $w.to_i, $h.to_i)
