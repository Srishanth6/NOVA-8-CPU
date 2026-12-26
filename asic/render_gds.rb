# Render the final GDS to a PNG with the SKY130 layer colours (KLayout batch mode).
# usage: klayout -z -nc -r render_gds.rb -rd gds=<file.gds> -rd out=<file.png> -rd w=<width> -rd h=<height>
app = RBA::Application.instance
mw = app.main_window
mw.load_layout($gds, 0)
lv = mw.current_view
lv.load_layer_props("/workspace/asic_tools/pdk/sky130A/libs.tech/klayout/tech/sky130A.lyp")
lv.max_hier
lv.zoom_fit
lv.save_image($out, $w.to_i, $h.to_i)
