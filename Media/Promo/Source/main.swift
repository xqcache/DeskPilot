import AppKit
typealias F = CGFloat
typealias C = NSColor
typealias P = NSPoint
typealias R = NSRect
typealias W = NSFont.Weight
let _ = NSApplication.shared
NSApp.appearance = NSAppearance(named:.aqua)
func c(_ v:Int,_ a:F=1)->C { C(srgbRed:F(v >> 16)/255,green:F((v>>8)&255)/255,blue:F(v&255)/255,alpha:a) }
let ink=c(0x202536),sec=c(0x656D80),muted=c(0x81899C),blue=c(0x296AF4), link=c(0x215FDE), bg=c(0xF7F8FB),line=c(0xE6E9F0),wash=c(0xEEF3FF),gray=c(0xF0F2F6),white=C.white,green=c(0x15996A), teal=c(0x11A597),orange=c(0xD7781C)
var g:CGContext {NSGraphicsContext.current!.cgContext}
func local(_ block:()->Void){g.saveGState();block();g.restoreGState()}
func move(_ x:F,_ y:F,_ s:F=1,_ block:()->Void){local{g.translateBy(x:x,y:y);g.scaleBy(x:s,y:s);block()}}
func shadow(_ a:F=0.07,_ b:F=7,_ d:F=2,_ block:()->Void){local{g.setShadow(offset:CGSize(width:0,height:-d),blur:b,color:c(0x152342,a).cgColor);block()}}
func box(_ x:F,_ y:F,_ w:F,_ h:F,_ r:F=0)->NSBezierPath { NSBezierPath(roundedRect:R(x:x,y:y,width:w,height:h),xRadius:r,yRadius:r) }
func rect(_ x:F,_ y:F,_ w:F,_ h:F,_ r:F,_ color:C,_ stroke:C?=nil,_ lw:F=1){let p=box(x,y,w,h,r);color.setFill();p.fill();if let s=stroke{s.setStroke();p.lineWidth=lw;p.stroke()}}
func grad(_ x:F,_ y:F,_ w:F,_ h:F,_ r:F,_ colors:[C],_ ang:F=90){NSGradient(colors:colors)!.draw(in:box(x,y,w,h,r),angle:ang)}
func poly(_ a:[(F,F)],_ color:C){let p=NSBezierPath(); for (i,v) in a.enumerated(){let pt=P(x:v.0,y:v.1);if i==0{p.move(to:pt)}else{p.line(to:pt)}};p.close();color.setFill();p.fill()}
func circ(_ x:F,_ y:F,_ d:F,_ col:C){rect(x-d/2,y-d/2,d,d,d/2,col)}
func hr(_ x:F,_ y:F,_ w:F){rect(x,y,w,0.85,0,line)}
func size(_ s:String,_ f:F,_ weight:W = .regular)->F{(s as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:f,weight:weight)]).width}
func t(_ s:String,_ x:F,_ y:F,_ f:F=14,_ col:C=ink,_ weight:W = .regular,_ align:Int=0,_ mono:Bool=false){
let font=mono ? NSFont.monospacedSystemFont(ofSize:f,weight:weight) : NSFont.systemFont(ofSize:f,weight:weight)
let a:[NSAttributedString.Key:Any]=[.font:font,.foregroundColor:col]
let sz=(s as NSString).size(withAttributes:a)
(s as NSString).draw(at:P(x:x-F(align)*sz.width/2,y:y-sz.height/2),withAttributes:a)}
func center(_ s:String,_ x:F,_ y:F,_ f:F=14,_ col:C=ink,_ weight:W = .regular){t(s,x,y,f,col,weight,1)}
func end(_ s:String,_ x:F,_ y:F,_ f:F=14,_ col:C=sec,_ weight:W = .regular){t(s,x,y,f,col,weight,2)}
func draw(_ img:NSImage,_ x:F,_ y:F,_ w:F,_ h:F){img.draw(in:R(x:x,y:y,width:w,height:h),from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:[.interpolation:NSImageInterpolation.high])}
func sym(_ name:String,_ x:F,_ y:F,_ d:F=16,_ col:C=sec,_ weight:W = .medium){
guard let img=NSImage(systemSymbolName:name,accessibilityDescription:nil)?.withSymbolConfiguration(.init(pointSize:22,weight:weight).applying(.init(paletteColors:[col]))) else {print("symbol",name);return}
let s=d/max(img.size.width,img.size.height);let w=img.size.width*s,h=img.size.height*s;draw(img,x-w/2,y-h/2,w,h)}
var icons=[String:NSImage]()
func app(_ name:String,_ x:F,_ y:F,_ d:F=38){
let path=["DP":"build/release/DeskPilot.app","Finder":"/System/Library/CoreServices/Finder.app","Terminal":"/System/Applications/Utilities/Terminal.app","Script":"/System/Applications/Utilities/Script Editor.app","Notes":"/System/Applications/Notes.app","Preview":"/System/Applications/Preview.app","Maps":"/System/Applications/Maps.app","Photos":"/System/Applications/Photos.app","Music":"/System/Applications/Music.app","Settings":"/System/Applications/System Settings.app"][name] ?? "/Applications/"+name+".app"
if icons[name]==nil {let f=["DP":"DeskPilot","Finder":"Finder","Terminal":"Terminal","Visual Studio Code":"Code","Safari":"AppIconUpdated","IINA":"iina","Google Chrome":"app"][name] ?? "AppIcon";icons[name]=NSImage(contentsOfFile:path+"/Contents/Resources/"+f+".icns")}
draw(icons[name]!,x-d/2,y-d/2,d,d)}
func card(_ x:F,_ y:F,_ w:F,_ h:F,_ r:F=16){shadow(0.035,5,2){rect(x,y,w,h,r,white)};rect(x,y,w,h,r,.clear,c(0x263858,0.085),0.9)}
func toggle(_ x:F,_ y:F,_ on:Bool=true,_ s:F=1){
move(x,y,s){rect(-36,-11,36,22,11,on ? blue : c(0xCBCEd6));shadow(0.21,2,1){circ(on ? -11 : -25,0,18,white)}}}
func btn(_ str:String,_ x:F,_ y:F,_ w:F,_ primary:Bool=false,_ icon:String="",_ h:F=31){
let col=primary ? white : ink
if primary{grad(x,y-h/2,w,h,h/2,[c(0x3881FF),blue])}else{shadow(0.05,3,1){rect(x,y-h/2,w,h,h/2,white,c(0xDDE1E9),0.9)}}
let dx:F=icon=="" ? 0:10
if dx>0{sym(icon,x+w/2-size(str,13,.medium)/2-10,y,15,col,.semibold)}
center(str,x+w/2+dx,y,13,col,.medium)}
func drop(_ str:String,_ right:F,_ y:F,_ w:F=145){rect(right-w,y-15,w,30,8,gray); t(str,right-w+12,y,13,ink,.medium);sym("chevron.up.chevron.down",right-15,y,12,sec,.semibold)}
func seg(_ labels:[String],_ sel:Int,_ x:F,_ y:F,_ w:F,_ h:F=32){
rect(x,y-h/2,w,h,10,c(0xE9ECF3));let step=(w-4)/F(labels.count)
for (i,label) in labels.enumerated(){let l=x+2+step*F(i); if i==sel {shadow(0.12,3,1){rect(l,y-h/2+2,step,h-4,8,white)}};center(label,l+step/2,y,13,i==sel ? ink:sec,i==sel ? .semibold:.regular)}}
func slider(_ x:F,_ y:F,_ w:F,_ value:F){rect(x,y-2.5,w,5,2.5,c(0xE4E8EF));if value>0{rect(x,y-2.5,w*value,5,2.5,blue)};shadow(0.18,3,1){circ(x+w*value,y,18,white)};rect(x+w*value-9,y-9,18,18,9,.clear,c(0x233747,0.14),0.8)}
func check(_ title:String,_ x:F,_ y:F,_ on:Bool=true){rect(x,y-7.5,15,15,4,on ? blue:white,on ? blue:c(0xC2C9D5));if on{sym("checkmark",x+7.5,y,13,white,.bold)};t(title,x+22,y,13)}
func keys(_ labels:[String],_ right:F,_ y:F){var xp=right;for str in labels.reversed(){let w=max(28,size(str,14)+15);xp-=w;rect(xp,y-13,w,28,6,c(0xD7DDE7));rect(xp,y-13,w,26,6,c(0xFAFBFD),c(0xDAE0EA),0.85);center(str,xp+w/2,y,14,ink,.medium);xp-=5}}
func label(_ s:String,_ x:F,_ y:F){t(s,x,y,15,ink,.semibold)}
func pair(_ s:String,_ sub:String,_ x:F,_ y:F){t(s,x,y-10,14,ink,.medium);t(sub,x,y+11,12.5,sec)}
let names=["概览","快捷键","访达增强","鼠标与滚动","滚动来缩放","显示器","窗口置顶","通用","权限管理","关于"]
let syms=["square.grid.2x2","command","folder","computermouse","plus.magnifyingglass","display","pin.fill","gearshape","lock.shield","info.circle"]
let hues=[0x2673F6,0x117BF5,0x1488F3,0xB43BE0,0x00AEBB,0xFA8126,0xF52A59,0x777E90,0x21B957,0x2471F6].map{c($0)}
let tops=[0x51ABFF,0x37B5FF,0x4EB9FF,0xE56AFF,0x32D5D9,0xFFB85D,0xFF6081,0xA8B1C2,0x55DF86,0x4CABFF].map{c($0)}
func badge(_ i:Int,_ x:F,_ y:F,_ d:F=40){grad(x-d/2,y-d/2,d,d,d*0.275,[tops[i],hues[i]],79);if i==5{rect(x-d*0.313,y-d*0.227,d*0.626,d*0.39,d*0.046,.clear,white,d*0.055);rect(x-d*0.13,y+d*0.22,d*0.26,d*0.045,0.7,white);rect(x-d*0.03,y+d*0.15,d*0.06,d*0.09,0,white)}else{sym(syms[i],x,y,d*0.69,white,.medium)}}
func shell(_ id:Int){
rect(0,0,1020,720,0,bg)
grad(0,0,213,720,0,[c(0xEEF1F8),c(0xE6ECFA),c(0xE5E9F6)],75)
rect(212,0,1,720,0,c(0xDCE1ED))
for (i,v) in [0xFE6058,0xFFBD44,0x28C840].enumerated(){circ(23+F(i)*20,26,12,c(v))}
app("DP",37,78,44);t("DeskPilot",66,78,18,ink,.bold)
rect(15,114,182,32,10,c(0xDCE2EE,0.9));sym("magnifyingglass",33,130,15);t("搜索设置",49,130,13,sec)
t("功能",27,222,12,sec,.medium);t("系统",27,510,12,sec,.medium)
for (i,y) in ([180,256,298,340,382,424,466,544,586,628] as [F]).enumerated(){
if i==id{shadow(0.07,5,2){rect(13,y-19,186,38,12,white)}}
badge(i,37,y,24);t(names[i],62,y,14,i==id ? link:ink,i==id ? .semibold:.regular)}
rect(24,663,164,1,0,c(0xD4DBE8));circ(33,689,7,green);t("后台运行中",47,689,12.5,sec,.medium);end("0.3.4",186,689,12,muted)
sym("chevron.left",258,29,16,sec);sym("chevron.right",293,29,16,c(0xB9C0CF));sym("circle.lefthalf.filled",857,29,17,sec)
btn("快捷面板",882,29,104,false,"switch.2",29)
t(names[id],248,85,25,ink,.bold)
if id>0 && id<=6{end("已启用",937,86,13,sec,.medium);toggle(986,86)}
}
func tabs(_ labels:[String],_ selected:Int){hr(248,157,738);var x:F=248
for (i,s) in labels.enumerated(){let w=size(s,14,.semibold)+8;center(s,x+w/2,135,14,selected==i ? link:sec,selected==i ? .semibold:.medium);if selected==i{rect(x,155,w,3,1.5,blue)};x+=w+26}}
func render(_ name:String,_ f:()->Void){
let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:2040,pixelsHigh:1440,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
let ctx=NSGraphicsContext(bitmapImageRep:rep)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current=NSGraphicsContext(cgContext:ctx.cgContext,flipped:true)
g.translateBy(x:0,y:1440);g.scaleBy(x:2,y:-2)
box(0,0,1020,720,19).addClip();f()
rect(0.4,0.4,1019.2,719.2,19,.clear,c(0x132545,0.13),0.8)
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"Media/Promo/PNG/"+name+".png"))
print(name)}

func trail(_ start:P,_ controls:[[F]],_ color:C,_ width:F,_ dotted:Bool=false) {
let p=NSBezierPath();p.move(to:start)
for a in controls{p.curve(to:P(x:a[4],y:a[5]),controlPoint1:P(x:a[0],y:a[1]),controlPoint2:P(x:a[2],y:a[3]))}
p.lineCapStyle = .round;p.lineWidth=width;if dotted {p.setLineDash([4,5],count:2,phase:0)};color.setStroke();p.stroke()}
func plane(_ x:F,_ y:F,_ s:F=1){move(x,y,s){
poly([(0,29),(104,0),(37,41)],c(0x76B3FF));poly([(37,41),(104,0),(44,68)],c(0x2253CF));poly([(44,68),(104,0),(46,44)],c(0x163CA4));poly([(46,44),(104,0),(80,61)],c(0x337DFA));poly([(0,29),(104,0),(32,36)],c(0xA2D6FF))}}
func sky(_ x:F,_ y:F,_ w:F,_ h:F,_ zoom:Bool=false,_ dark:Bool=false){
local{
box(x,y,w,h,12).addClip()
grad(x,y,w,h,0,dark ? [c(0x111736),c(0x5953A0),c(0xF79088),c(0x394B9F)] : [c(0x8BC5FC),c(0xD4E9FF),c(0xFFEDDA),c(0x9DCFF6)],90)
g.translateBy(x:x,y:y);g.scaleBy(x:w/300,y:h/330)
if zoom {g.translateBy(x:-30,y:-28);g.scaleBy(x:1.25,y:1.25)}
let sun=dark ? c(0xFFEDCD):c(0xFFFDEE)
circ(208,94,93,sun.withAlphaComponent(0.16));circ(208,94,67,sun.withAlphaComponent(0.21));circ(208,94,44,sun)
for (i,v) in [(22,84),(90,107),(225,76),(150,124),(-12,65)].enumerated(){rect(F(v.0),F(v.1),i%2==0 ? 55:37,2,1,c(0xFFFFFF,0.54))}
for (x,y,s) in [(88,62,1.0),(116,52,0.72),(133,77,0.56)] as [(F,F,F)]{
move(x,y,s){trail(P(x:0,y:0),[[4,0,8,1,10,5],[12,0,17,-2,22,-3]],c(0x456398),1.7)}}
poly([(0,150),(60,120),(122,163),(178,138),(194,145),(251,109),(300,139),(300,249),(0,249)],dark ? c(0x6D639E):c(0xB5CCF2))
poly([(0,192),(47,152),(60,155),(106,110),(133,144),(142,141),(201,184),(300,151),(300,245),(0,245)],dark ? c(0x444384):c(0x85AFE8))
poly([(106,110),(133,144),(142,141),(201,184),(165,179),(128,159),(118,135)],dark ? c(0x353063):c(0x709AD6))
poly([(77,139),(106,110),(128,138),(112,128),(107,133),(98,125)],c(0xFFFFFF,0.9))
poly([(0,155),(45,171),(93,176),(131,202),(300,226),(0,226)],dark ? c(0x333264):c(0x6394D1))
poly([(300,138),(236,169),(206,173),(146,216),(300,224)],dark ? c(0x272259):c(0x497FBF))
grad(0,214,300,116,0,dark ? [c(0x6867AB),c(0x2C3775)]:[c(0xACDFF7),c(0x468FD9)],90)
for i in 0..<18{rect(F((i*73)%300),218+F((i*13)%80),F(12+i%4*9),1.6,0.8,c(0xFFFFFF,0.43))}
for i in 0..<2{
let color=i==0 ? c(0x315F9F):c(0x183E79)
if i==0 {poly([(0,183),(135,249),(0,244)],color)}else{poly([(300,204),(154,275),(300,283)],color)}
for n in 0..<32{let q=F(n)*3.6;let h=F(12+(n*83)%32)*(1-q/138);let x=i==0 ? q:300-q;let y:F=(i==0 ? 185:206)+q*0.49
poly([(x-h*0.22,y+4),(x,y-h),(x+h*0.22,y+4)],color)}}
poly([(0,240),(168,306),(231,330),(0,330)],c(0x143465))
for i in 0..<32{let x=F(i*5),y=243+x*0.40,h=F(19+(i*37)%67)*(1-x/170)
for j in 0...3{let f=F(j);let k=y-h+f*h*0.21
poly([(x-h*(0.09+f*0.022),k+h*0.41),(x,k),(x+h*(0.09+f*0.022),k+h*0.41)],c(0x143465))}}
}}
func preview(_ zoom:Bool=false){
label(zoom ? "缩放预览":"滚动预览",700,193)
sym("arrow.counterclockwise",940,193,14,link);end("重置",985,193,13,link,.medium)
card(698,216,288,436);sky(710,228,264,319,zoom)
if zoom {rect(804,492,84,32,16,c(0x173569,0.68));center("125%",846,508,15,white,.semibold)}
else{rect(962,249,4,274,2,c(0xFFFFFF,0.29));rect(962,331,4,68,2,c(0xFFFFFF,0.95))}
sym(zoom ? "plus.magnifyingglass":"computermouse",842,575,22,blue)
center(zoom ? "在图中滚动，试试缩放":"在图中滚动，感受变化",842,604,14,ink,.semibold)
center(zoom ? "预览时无需按住触发键":"调整左侧参数后即可试用",842,628,12.5,sec)
}
func mouse(_ zoom:Bool=false){shell(zoom ? 4:3);tabs(zoom ? ["触发与手感","各应用选项","高级"]:["滚动","应用例外","按键映射"],0)
preview(zoom)
if !zoom{
label("滚动方式",250,193);card(248,216,430,162)
for (i,s) in ["平滑滚动","平滑方向","反向滚动"].enumerated(){let y=243+F(i)*54;t(s,268,y);if i<2{hr(268,y+27,390)}}
toggle(658,243);check("垂直",532,297);check("水平",610,297,false);toggle(658,351,false)
label("滚动手感",250,413)
card(248,436,430,216)
for (i,s) in ["每格距离","滚动速度","滚动阈值","平滑时长"].enumerated(){
let y=463+F(i)*54;t(s,268,y);slider(382,y,180,[0.256,0.111,0,0.246][i]);end(["52 像素","1.0×","0 像素","190 毫秒"][i],658,y,13,ink,.medium)
if i<3{hr(268,y+27,390)}}
sym("info.circle",257,677,15,sec);t("仅调整鼠标滚轮，触控板保留系统手感。",272,677,12.5,sec)
}else{
label("触发方式",250,193);card(248,216,430,188)
t("触发按键",268,248);drop("⌃  Control",658,248,154);hr(268,279,390)
t("默认方式",268,311);drop("模拟捏合手势",658,311,154);hr(268,342,390)
t("反转缩放方向",268,373);toggle(658,373,false)
label("缩放手感",250,441);card(248,464,430,76);t("缩放速度",268,502);slider(370,502,211,0.27);end("1.0×",658,502,14,ink,.medium)
keys(["⌃ Control"],351,587);sym("plus",370,587,14);sym("computermouse",398,587,23);sym("arrow.up.arrow.down",422,587,14)
t("按住 Control 并滚动鼠标滚轮，即可放大或缩小。",250,631,13,sec)
t("不支持捏合的应用，可单独改用 ⌘ + / −。",250,656,13,sec)
}}

func hero(_ x:F,_ y:F,_ w:F,_ h:F){
move(x,y){local{box(0,0,w,h,18).addClip();grad(0,0,w,h,0,[c(0xE4EFFF),c(0xDBE9FF),c(0xC5E2FF)],12)
for (i,z) in [(620,74),(515,130),(700,52),(440,116)].enumerated(){let xp=F(z.0),yp=F(z.1);let cl=c(0xFFFFFF,i%2==0 ? 0.36:0.48)
let path=NSBezierPath();path.move(to:P(x:xp-110,y:h));path.curve(to:P(x:xp-34,y:yp+32),controlPoint1:P(x:xp-113,y:yp+50),controlPoint2:P(x:xp-75,y:yp+20));path.curve(to:P(x:xp+65,y:yp+42),controlPoint1:P(x:xp-9,y:yp-36),controlPoint2:P(x:xp+65,y:yp-8));path.line(to:P(x:xp+106,y:h));path.close();cl.setFill();path.fill()}
trail(P(x:310,y:h+2),[[372,67,487,40,483,77],[480,105,401,88,548,60]],c(0x6E9AEF),1.7,true)
shadow(0.08,10,6){plane(542,20,1.13)}
for (x,y) in [(400,27),(684,52),(524,102)]{sym("sparkle",F(x),F(y),16,c(0xFFFFFF,0.8))}}}}
func home(){shell(0)
hero(248,124,738,142);t("DeskPilot",274,164,24,ink,.bold)
circ(279,198,8,green);t("6 个功能已启用",292,198,14,ink,.medium)
t("所有快捷键均已注册",274,230,13,sec)
label("功能",250,301);btn("暂停全部",884,301,102,false,"pause.fill",29)
let subs=["5 条全局快捷键","3 个一级菜单 · 1 个分组","平滑滚动 · 2 个例外","Control + 滚轮 · 3 条应用规则","2 台显示器","1 个窗口已置顶"]
for i in 0..<6 {let x:F=248+F(i%2)*377,y:F=330+F(i/2)*116
card(x,y,361,102);badge(i+1,x+39,y+51,40);t(names[i+1],x+77,y+37,16,ink,.semibold)
t(subs[i],x+77,y+65,13,sec);toggle(x+338,y+51,true,0.9);sym("chevron.right",x+86+size(names[i+1],16,.semibold),y+37,11,muted)}}
func hotkeys(){shell(1)
label("全局快捷键",249,145);t("5",335,145,14,muted);btn("新增快捷键",859,145,127,true,"plus")
card(248,177,738,444)
t("动作",271,201,12,sec);center("组合键",735,201,12,sec);center("启用",898,201,12,sec)
let rows=[("Terminal","新建终端窗口","终端  ·  每次新建窗口",["⌃","⌥","⌘","T"]),("Finder","新建访达窗口","访达  ·  每次新建窗口",["⌃","⌘","E"]),("Visual Studio Code","打开 VS Code","Visual Studio Code  ·  启动或激活",["⌃","⌥","V"]),("","打开项目目录","Shell 命令  ·  后台执行",["⌃","⌥","P"]),("Script","播放或暂停音乐","AppleScript  ·  直接输入",["⌥","⌘","M"])]
for (i,r) in rows.enumerated(){let y=265+F(i)*79;hr(269,y-40,696)
if r.0=="" {rect(272,y-16,32,32,9,c(0x293753));sym("chevron.left.forwardslash.chevron.right",288,y,22,white)}else{app(r.0,288,y,40)}
pair(r.1,r.2,324,y);keys(r.3,735+F(r.3.count*33-5)/2,y);toggle(916,y);sym("ellipsis",953,y,19,sec,.bold)}
sym("checkmark.circle",259,650,17,green);t("5 条快捷键均已注册",275,650,13,sec)}
func finder(){shell(2)
label("右键菜单",250,143);btn("新建分组",738,143,113,false,"folder.badge.plus");btn("添加菜单项",863,143,123,true,"plus")
card(248,173,738,293)
for (i,s) in ["在终端中打开","在 VS Code 中打开","创建文件","创建 TXT","创建 Markdown","创建 DOCX"].enumerated(){
let y=199+F(i)*43
if i<3{if i>0{hr(268,y-21,698)}
if i==2{sym("chevron.down",266,y,12);sym("folder.fill",295,y,24,blue);t("3 项",397,y,12,sec)}
else {app(i==0 ? "Terminal":"Visual Studio Code",295,y,31)}
t(s,324,y,14,ink,.medium)
}else{
rect(294,y-29,1,31,0,c(0xD5DDEB));rect(294,y,20,1,0,c(0xD5DDEB))
sym(i==4 ? "doc.richtext":"doc.text",334,y,19,i==5 ? link:sec)
t(s,354,y,13.5)}
toggle(917,y,true,0.86);sym("ellipsis",953,y,18,sec,.bold)}
sym("plus",334,447,14,link);t("添加子菜单项",351,447,12.5,link,.medium);t("添加文件类型",460,447,12.5,link,.medium)
label("右键预览",250,500);t("仅预览，不会执行动作",332,500,12,sec);seg(["空白处","文件夹","文件","多选"],0,684,500,302,30)
grad(248,527,738,158,16,[c(0xCAE6FF),c(0xB8C9F4),c(0xB7C2F3)],32)
sym("folder.fill",336,587,50,white);center("当前文件夹",336,632,13,c(0x2B4C75),.medium)
for j in 0...1{let x=417+F(j)*236,y=544+F(j)*10,w:F=j==0 ? 240:196
shadow(0.15,12,5){rect(x,y,w,112,13,c(0xF8FAFF,0.96),c(0xFFFFFF,0.85))}
for k in 0..<3{let yp=y+23+F(k)*33;let on=j==0 && k==2
if on{rect(x+5,yp-15,w-10,30,7,blue);sym("chevron.right",x+w-21,yp,12,white)}
sym(j==0 ? ["terminal","chevron.left.forwardslash.chevron.right","folder"][k]:"doc.text",x+23,yp,16,on ? white:ink)
t((j==0 ? ["在终端中打开","在 VS Code 中打开","创建文件"]:["创建 TXT","创建 Markdown","创建 DOCX"])[k],x+42,yp,13,on ? white:ink)}}}


func desktop(_ x:F,_ y:F,_ w:F,_ h:F,_ dark:Bool=false){
local{box(x,y,w,h,8).addClip();g.translateBy(x:x,y:y);g.scaleBy(x:w/160,y:h/100);grad(0,0,160,100,0,dark ? [c(0x111943),c(0x51256F),c(0xD64A85)]:[c(0x6F9EFF),c(0x86CBFF),c(0xFFEED5)],40)
for i in 0...2 {let p=NSBezierPath();let v=F(i)*24
p.move(to:P(x:-15,y:42+v));p.curve(to:P(x:174,y:0+v),controlPoint1:P(x:70,y:-23+v),controlPoint2:P(x:75,y:120+v));p.line(to:P(x:174,y:140));p.line(to:P(x:-15,y:140));p.close()
let color=(dark ? [0x6D54EA,0x353378,0x181D48]:[0x5AB9FF,0x497AF7,0x4846CA])[i];NSGradient(starting:c(color).blended(withFraction:0.3,of:white)!,ending:c(color))!.draw(in:p,angle:65)}
}}
func displays(){shell(5)
label("已连接的显示器",250,144);btn("检测 DDC/CI",854,144,132,false,"arrow.clockwise")
for i in 0...1{let y=175+F(i)*181
card(248,y,738,165)
rect(276,y+35,128,81,7,ink);desktop(280,y+39,120,73,i==1)
rect(330,y+116,20,11,1,c(0xB6BECE));rect(312,y+126,56,4,2,c(0xA7B3C8))
t(i==0 ? "外接显示器":"macrdp",436,y+33,16,ink,.semibold)
if i==0{drop("DDC/CI",962,y+33,112)}else{end("软件调光",962,y+33,13,sec)}
let b=y+(i==0 ? 82:84)
sym("sun.max",446,b,19,ink);t("亮度",466,b);slider(531,b,347,i==0 ? 0.72:0.92);end(i==0 ? "72%":"94%",960,b,14,ink,.medium)
if i==0{sym("speaker.wave.2",446,y+128,20,ink);t("音量",466,y+128);slider(531,y+128,268,0.36);end("36%",861,y+128,14,ink,.medium);btn("静音",888,y+128,74,false,"",27)}
else{t("虚拟显示器使用软件调光",436,y+130,12.5,sec);end("恢复软件亮度",960,y+130,13,link,.medium)}
}
label("控制方式",250,556);card(248,580,738,105);t("用键盘控制主屏幕亮度、音量和静音",271,607);toggle(963,607);hr(271,633,692);t("在快捷面板显示音量",271,659);toggle(963,659)}
func pinsPage(){shell(6)
label("置顶镜像",250,144);card(248,169,738,150)
desktop(267,187,180,114)
shadow(0.22,7,4){rect(319,208,109,72,6,c(0xFFFFFF,0.9))}
for j in 0..<3{circ(327+F(j)*6,215,3,c(0xBBC3D3))}
rect(327,225,93,46,4,c(0xD2DFFF));sym("pin.fill",373,248,23,blue)
pair("鼠标穿透","开启后可直接操作镜像下方的窗口",473,208);toggle(963,208,false);hr(473,244,490)
t("不透明度",473,280);slider(579,280,304,0.875);end("90%",963,280,14,ink,.medium)
label("选择窗口",250,361);btn("点选窗口",651,361,119,true,"scope");drop("全部应用",936,361,147);sym("arrow.clockwise",968,361,18,link)
card(248,390,738,232)
for (i,row) in [("Notes","迭代计划","备忘录"),("Safari","Apple 开发者文档","Safari 浏览器"),("Visual Studio Code","DeskPilot — App.swift","Visual Studio Code"),("Finder","projects","访达")].enumerated(){let y=419+F(i)*58
app(row.0,286,y,37);t(row.1,320,y,14,ink,.medium);t(row.2,650,y,13,sec);if i==0{sym("pin.fill",853,y,15,link);btn("取消置顶",875,y,91,false,"",28)}else{btn("置顶",891,y,75,false,"pin",28)};if i<3{hr(269,y+29,696)}}
t("置顶仅显示实时镜像，编辑内容请回到原窗口。",250,656,13,sec);end("取消全部置顶",983,656,13,link,.medium)}
func general(){shell(7)
label("启动",250,141);card(248,164,738,69);badge(7,287,199,32);pair("登录时启动","登录 Mac 后自动在菜单栏运行 DeskPilot",319,199);toggle(962,199)
label("外观",250,269);card(248,292,738,171)
for i in 0..<3{let x:F=293+F(i)*232
if i==0{rect(x-5,308,194,117,13,.clear,blue,2.3)}
for j in 0...1{local{
let dark=i==2 || (i==0 && j==1)
box(x+F(j)*92,313,92,107,0).addClip();desktop(x,313,184,107,dark)
shadow(0.15,7,3){rect(x+29,330,126,75,7,dark ? c(0x222637):white)}
rect(x+29,330,42,75,7,dark ? c(0x393E53):c(0xE7ECF7));rect(x+60,330,11,75,0,dark ? c(0x393E53):c(0xE7ECF7))
rect(x+35,349,30,9,3,blue);for k in 0...2{rect(x+79,349+F(k)*14,64,7,3,dark ? c(0x555D71):c(0xE8ECF3))}
for k in 0..<3{circ(x+37+F(k)*6,338,3.5,[c(0xFF6459),c(0xFFBB3A),green][k])}
}}
center(["跟随系统","浅色","深色"][i],x+92,443,13,i==0 ? link:ink,.medium)}
label("配置备份",250,499);card(248,522,738,101)
sym("externaldrive",287,572,25,blue);pair("DeskPilot 备份","包含命令、脚本和路径，请妥善保管。",318,572);btn("恢复备份…",735,572,107);btn("导出备份…",854,572,107)
t("仅可恢复 DeskPilot 导出的完整备份。",250,651,13,sec)}
func privacy(){shell(8)
label("系统权限",250,143);btn("重新检查",870,143,115,false,"arrow.clockwise")
card(248,174,738,291)
let rows=[("accessibility","辅助功能","控制滚轮、鼠标侧键和媒体键","已开启"),("rectangle.inset.filled.and.person.filled","屏幕录制","置顶窗口需要读取画面，无需开启「仅系统录音」","待开启"),("folder.fill","访达扩展","在访达右键菜单中显示自定义动作","已开启"),("gearshape.2.fill","自动化","脚本首次控制其他应用时，系统会单独询问","按需授权")]
for (i,r) in rows.enumerated(){let y=211+F(i)*72
if i==1{rect(258,y-31,718,62,12,c(0xFFFAF1))}
let cl=[blue,c(0xE88E2F),teal,c(0x8467DA)][i]
rect(269,y-18,36,36,10,cl.withAlphaComponent(0.11));sym(r.0,287,y,23,cl);pair(r.1,r.2,320,y)
let hue=i==1 ? orange:i==3 ? sec:green
if i != 3{circ(758,y,7,hue)};end(r.3,816,y,13,hue,.medium)
btn("打开设置",844,y,120,i==1,"arrow.up.right",29);if i==0 || i==3{continue};if i==2{hr(270,y+36,693)}}
label("手动添加 DeskPilot",250,503)
card(248,527,738,155);rect(266,544,188,120,12,wash)
let p=box(266,544,188,120,12);p.setLineDash([5,4],count:2,phase:0);c(0x79A5FF).setStroke();p.stroke()
app("DP",360,586,60);sym("hand.draw",326,636,17,link);t("按住拖动",341,636,13,link,.medium)
t("先在系统设置中解锁，再拖入应用",480,559,15,ink,.semibold)
t("将左侧图标拖到权限列表，或拖入「＋」打开的选取窗口。",480,586,13,sec)
t("浮窗只在手动打开时显示，拖放结束后自动收起。",480,608,13,sec)
btn("悬浮显示",480,646,111,false,"macwindow.on.rectangle",29);btn("在访达中显示",601,646,119,false,"",29);btn("复制路径",730,646,100,false,"",29)}
func about(){shell(9)
card(248,126,738,535);hero(248,126,738,142);rect(249,246,736,22,0,c(0xE0EDFF,0.01))
app("DP",617,257,112);center("DeskPilot",617,337,28,ink,.bold);center("版本 0.3.4",617,371,14,sec)
center("SwiftUI  ·  AppKit  ·  Finder Sync",617,401,13,sec)
hr(296,446,642);center("项目与致谢",617,483,16,ink,.semibold)
center("KeyPilot   ·   FinderOpenHere   ·   MousePilot   ·   MonitorControl",617,520,14,sec)
center("Mos   ·   ScrollToZoom   ·   Topit",617,547,14,sec)
btn("查看来源与许可",534,603,166,false,"doc.text",34)}


func appMenu(_ x:F,_ y:F,_ w:F=260){
shadow(0.19,16,6){rect(x,y,w,122,14,c(0xFBFCFF),c(0xD3DAE8))}
for (i,r) in [("Safari","当前应用 · Safari"),("square.stack","运行中的应用程序"),("folder","从访达中选择…")].enumerated(){
let yp=y+23+F(i)*38
if i==0 {app("Safari",x+24,yp,24)}else{sym(r.0,x+24,yp,18,sec)}
if i==1{sym("chevron.right",x+w-20,yp,13,sec)}
t(r.1,x+46,yp,13.5,ink,.medium)
}}
func rules(_ zoom:Bool){
shell(zoom ? 4:3);tabs(zoom ? ["触发与手感","各应用选项","高级"]:["滚动","应用例外","按键映射"],1)
label(zoom ? "为应用单独设置缩放方式":"使用系统滚动的应用",250,203);btn("添加应用",871,203,115,true,"plus")
let rows=zoom ? [("Safari","Safari 浏览器","模拟捏合手势"),("Visual Studio Code","Visual Studio Code","⌘ + / −"),("Maps","地图","停用")]:[("IINA","IINA","系统滚动"),("Typora","Typora","系统滚动")]
card(248,235,738,F(rows.count)*77)
for (i,row) in rows.enumerated(){
let y=273+F(i)*77
app(row.0,289,y,43);t(row.1,326,y,14,ink,.medium)
if zoom{drop(row.2,913,y,165)}else{end(row.2,909,y,13,sec)}
sym("minus.circle",949,y,19,muted);if i>0{hr(270,y-38,693)}}
let y=266+F(rows.count)*77
sym("info.circle",258,y,16,sec);t(zoom ? "移除应用后，缩放方式会恢复为全局设置。":"这些应用不使用平滑滚动，移除后恢复全局设置。",274,y,13,sec)
if !zoom {appMenu(746,224,240)}}
func mapping(){
shell(3);tabs(["滚动","应用例外","按键映射"],2)
label("鼠标侧键",250,197);card(248,220,738,192)
grad(270,240,195,152,12,[c(0xEFF3FA),c(0xE4EBF9)])
shadow(0.10,9,4){rect(316,257,81,116,40,white,c(0xCDD4DF))}
rect(356,258,1,40,0,line);rect(352,275,9,25,4.5,c(0xCBD3DF))
for j in 0...1{let y=303+F(j)*29;rect(314,y-12,6,23,3,blue);rect(292,y,22,1,0,blue);circ(289,y,19,blue);center(j==0 ? "4":"3",289,y,11,white,.bold)}
t("映射鼠标侧键",493,254);toggle(962,254)
for i in 0...1 {let y=316+F(i)*60;hr(493,y-31,469);t(i==0 ? "侧键 3":"侧键 4",493,y);drop(i==0 ? "后退":"前进",962,y,165)}
label("按住修饰键滚动",250,450);card(248,474,738,171)
for (i,s) in ["加速滚动","切换滚动轴","临时禁用"].enumerated(){let y=503+F(i)*57
t(s,271,y);drop(["⌥  Option","⇧  Shift","无"][i],962,y,165);if i>0{hr(271,y-29,691)}}
t("侧键同时用于缩放时，优先触发缩放。",250,674,13,sec)}
func advanced(){shell(4);tabs(["触发与手感","各应用选项","高级"],2)
label("触控板与连续滚动设备",250,203);card(248,226,738,166)
for i in 0...1{let y=268+F(i)*82
sym(i==0 ? "rectangle.and.hand.point.up.left":"wind",290,y,26,i==0 ? blue:teal)
pair(i==0 ? "接管连续滚动设备":"允许惯性缩放",i==0 ? "在触控板上也可使用设置的触发键缩放。":"手指离开触控板后，缩放逐渐停止。",325,y);toggle(962,y,i==0)}
hr(271,309,691)
sym("info.circle",258,427,16);t("如果希望保留触控板的原生手势，可关闭接管。",274,427,13,sec)}
func quick(_ opened:Bool=false){
grad(0,0,1020,720,0,[c(0xD6E5FA),c(0xD2DEF8),c(0xABBCE6)],45)
rect(0,0,1020,32,0,c(0xFFFFFF,0.48))
sym("apple.logo",23,16,18,ink);t("Safari 浏览器",49,16,14,ink,.bold);t("文件      编辑      显示      历史记录",160,16,13,ink)
rect(494,2,32,28,8,c(0x344877,0.15));sym("paperplane",510,16,18,ink)
for (i,v) in ["wifi","magnifyingglass","switch.2"].enumerated(){sym(v,777+F(i)*37,16,18,ink)}
end("周四   10:24",996,16,13,ink,.medium)
shadow(0.18,28,9){rect(313,43,394,639,24,c(0xF6F8FE,0.98),c(0xFFFFFF,0.83))}
poly([(500,44),(510,35),(520,44)],c(0xF6F8FE))
app("DP",350,77,34);t("DeskPilot",376,77,17,ink,.bold);sym("gearshape",671,77,20,sec)
card(329,105,362,195)
app("Safari",360,134,35);t("Safari 浏览器",386,134,14,ink,.semibold);sym("chevron.down",492,134,12,ink)
end("跟随前台",672,134,12,sec);hr(347,160,326)
for(i,s) in ["平滑滚动","滚动来缩放","窗口置顶"].enumerated(){let y=184+F(i)*45;badge(i==0 ? 3:i==1 ? 4:6,359,y,24);t(s,383,y,13.5,ink,.medium)
if i==2{rect(500,y-14,93,28,14,wash);sym("scope",516,y,16,link);t("点选窗口",530,y,12.5,link,.semibold)}
if i==0{toggle(672,y,true,0.88)}else{end(i==1 ? "模拟捏合":"窗口列表",652,y,13,link,.medium);sym("chevron.down",667,y,12,link)}}
card(329,312,362,122)
badge(5,359,338,24);t("外接显示器",383,338,14,ink,.semibold);sym("ellipsis",663,338,18,sec,.bold)
for i in 0...1{let y=374+F(i)*37;sym(i==0 ? "sun.max":"speaker.wave.2",359,y,19,ink);slider(385,y,228,i==0 ? 0.72:0.36);end(i==0 ? "72%":"36%",671,y,13,ink,.medium)}
t("全局开关",339,459,13,sec,.semibold);card(329,480,362,137)
for i in 0...5{let x:F=358+F(i%2)*177,y:F=504+F(i/2)*44;badge(i+1,x,y,23);t(names[i+1],x+20,y,13,ink,.medium);toggle(x+137,y,true,0.8)}
badge(8,352,648,22);t("权限管理",373,648,13,sec,.medium);end("退出 DeskPilot",678,648,13,sec,.medium)
if opened{
let x:F=475,y:F=153
shadow(0.15,15,5){rect(x,y,245,154,14,c(0xFBFCFF),line)}
for (i,r) in ["跟随当前活动应用","固定选择 Safari","运行中的应用程序","从访达中选择…"].enumerated(){let yp=y+22+F(i)*36
if i==2{rect(x+5,yp-16,235,32,8,blue);sym("chevron.right",x+222,yp,12,white)}
if i==0{sym("checkmark",x+19,yp,15,link)}
t(r,x+35,yp,13.5,i==2 ? white:ink,.medium)}
shadow(0.18,15,6){rect(716,220,265,200,14,c(0xFBFCFF),line)}
for(i,row) in [("Safari","Safari 浏览器","428"),("Terminal","终端","1152"),("Visual Studio Code","Visual Studio Code","4022"),("Finder","访达","402"),("Notes","备忘录","652")].enumerated(){let yp=244+F(i)*38
app(row.0,741,yp,27);t(row.1,764,yp,13.5);end(row.2,964,yp,12.5,muted)}
}}


func input(_ text:String,_ x:F,_ y:F,_ w:F){rect(x,y-16,w,32,8,white,c(0xD7DDE7));t(text,x+12,y,14)}
func editor(_ mode:Int){
let isMenu=mode>=3,group=mode==4,script=mode==1 || mode==2 || mode==5
if isMenu{finder()}else{hotkeys()}
rect(0,0,1020,720,0,c(0x192644,0.22))
let h:F=[458,628,522,513,304,676][mode]
move(200,(720-h)/2){
shadow(0.22,34,14){rect(0,0,620,h,21,white,line)}
badge(isMenu ? 2:1,44,38,30);t(group ? "编辑菜单分组":isMenu ? "编辑菜单项":"编辑快捷键",72,38,18,ink,.semibold)
end("启用",544,38,13,sec);toggle(590,38,true,0.88);hr(0,73,620)
t("名称",31,111);input(["新建终端窗口","打开项目目录","播放或暂停音乐","创建 Markdown","创建文件","在编辑器中打开"][mode],145,111,444)
if isMenu{
if !group{t("所属菜单",31,159);drop(mode==3 ? "创建文件":"一级菜单",589,159,444)}
let y:F=group ? 164:207
t("显示位置",31,y)
for (i,s) in ["空白处","文件夹","文件","多选"].enumerated(){check(s,146+F(i)*110,y,true)}
if group {t("保存后可在分组下添加菜单项或文件类型。",145,204,13,sec)}
else{t("动作类型",31,258);seg(["打开应用","Shell 命令","AppleScript","创建文件"],mode==3 ? 3:1,145,258,444)
if mode==3{t("文件类型",31,313);drop("Markdown",589,313,444);t("默认文件名",31,365);input("新建文档",145,365,395);end(".md",584,365,14,sec,.medium);t("遇到同名文件时自动追加序号，保留原文件。",145,404,13,sec)}
else {t("传入路径",31,308);seg(["所选项目本身","文件所在目录"],0,145,308,285);check("工作目录跟随右键位置",31,350,true)}
}
}else{
t("组合键",31,162);let a=[["⌃","⌥","⌘","T"],["⌃","⌥","P"],["⌥","⌘","M"]][mode]
keys(a,145+F(a.count*33-5),162);btn("重新录制",479,162,110,false,"keyboard",29)
t("动作类型",31,215);seg(["打开应用","Shell 命令","AppleScript","内部动作"],mode,145,215,444)
if mode==0 {t("应用",31,277);app("Terminal",162,277,37);t("终端",190,277,14,ink,.medium);btn("选择应用…",481,277,108)
t("已在运行时",31,331);drop("每次新建窗口",589,331,444);t("每次按下快捷键都会打开新的终端窗口。",145,366,13,sec)}
}
if script{
let y:F=mode==5 ? 393:269
seg(["直接输入","选择脚本文件"],0,30,y,224,30);end(mode==2 ? "AppleScript":"Shell 命令",588,y,13,sec,.medium)
let hh:F=mode==5 ? 74:mode==2 ? 131:101
rect(30,y+27,560,hh,11,c(0xF6F8FC),line)
let purple=c(0x8344C2),str=c(0xAD452A)
func code(_ i:Int,_ chunks:[(String,C)]){
let yp=y+52+F(i)*24
t(String(i+1),46,yp,13,muted,.regular,0,true)
var x:F=75
for (s,col) in chunks{t(s,x,yp,13.5,col,.medium,0,true);x+=(s as NSString).size(withAttributes:[.font:NSFont.monospacedSystemFont(ofSize:13.5,weight:.medium)]).width}}
if mode==2{code(0,[("tell application ",purple),("\"Music\"",str)])
code(1,[("    playpause",link)])
code(2,[("end tell",purple)])}
else if mode==1{code(0,[("# 在访达中打开项目目录",green)]);code(1,[("open ",purple),("\"$HOME/Workspace/projects\"",str)])}
else{code(0,[("open ",purple),("-a ",link),("\"Visual Studio Code\" ",str),("\"$@\"",str)])}
if mode != 2{
let row=y+hh+56
t("运行方式",31,row);seg(["后台执行","新终端窗口"],0,145,row,240)
t("解释器",31,row+47);drop("/bin/zsh",333,row+47,188);check("加载 ~/.zshrc",363,row+47,true)
if mode==1{t("工作目录",31,row+94);input("~",145,row+94,324);btn("浏览…",487,row+94,102)}
}}
hr(0,h-69,620)
if !group{if isMenu{drop("空白处",148,h-34,118);btn("预览参数",160,h-34,103)}else{btn("测试运行",30,h-34,112,false,"play")}}
btn("取消",394,h-34,91);btn("保存",496,h-34,94,true)
}}
func floatDesign(){privacy()
shadow(0.21,26,12){rect(683,76,285,235,20,c(0xFAFBFF),white)}
circ(703,98,11,c(0xFF655A));center("拖动 DeskPilot",826,99,14,ink,.semibold)
rect(699,122,253,100,13,wash)
let p=box(699,122,253,100,13);p.setLineDash([5,4],count:2,phase:0);c(0x76A2FF).setStroke();p.stroke()
app("DP",747,172,65);t("DeskPilot.app",791,158,15,ink,.semibold);sym("hand.draw",799,185,18,link);t("按住拖动",816,185,13,link,.medium)
center("拖到权限列表，松手后浮窗自动收起",825,246,13,sec)
center("在访达中显示",826,282,14,link,.medium)}
func more(){hotkeys();shadow(0.15,13,5){rect(777,280,194,130,14,c(0xFAFBFF),line)}
for (i,s) in ["编辑快捷键","复制","删除…"].enumerated(){let y=305+F(i)*40
let col=i==2 ? c(0xDB3845):ink
sym(["pencil","doc.on.doc","trash"][i],802,y,16,col);t(s,825,y,14,col)}
hr(790,365,166)}
