local Capture=require("app.input_capture")
local chosen=Capture.choose({}, {left_x=0.91,left_y=0.89,right_x=0.14},0.90)
assert(chosen=="Axis:left_x+","the first axis above 0.90 must win; 0.89 and 0.14 must not")
assert(Capture.choose({left_x=0.91,right_x=0.95},{left_x=0.92,right_x=0.96},0.90)==nil,
 "axes that were already held must not recapture")
assert(Capture.choose({left_x=0.89},{left_x=0.90},0.90)==nil,
 "exactly 0.90 does not cross the strict threshold")
assert(Capture.choose({left_x=0.89},{left_x=0.91},0.90)=="Axis:left_x+")
assert(Capture.choose({left_trigger=0.89},{left_trigger=0.95},0.90)=="Axis:left_trigger+",
 "analog triggers must be capturable")
assert(Capture.choose({right_y=-0.89},{right_y=-0.92},0.90)=="Axis:right_y-")
print("Analog input capture tests passed.")
