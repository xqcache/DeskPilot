func selectionDemo(_ state:Int) {
grad(0,0,1020,720,0,[c(0xD6E5FA),c(0xD2DEF8),c(0xABBCE6)],45)
rect(0,0,1020,32,0,c(0xFFFFFF,0.48))
sym("apple.logo",23,16,18,ink);t("预览",49,16,14,ink,.bold);t("文件      编辑      显示      前往      工具",109,16,13,ink)
sym("paperplane",510,16,18,ink)
for (i,v) in ["wifi","magnifyingglass","switch.2"].enumerated(){sym(v,777+F(i)*37,16,18,ink)}
end("周四   10:24",996,16,13,ink,.medium)
func dots(_ x:F,_ y:F) {for (i,v) in [0xFE6058,0xFFBD44,0x28C840].enumerated(){circ(x+F(i)*19,y,12,c(v))}}
shadow(0.17,28,9){rect(70,128,668,510,18,white)}
rect(70,128,668,510,18,c(0xFAFBFE));dots(94,153)
sym("sidebar.left",179,153,18);sym("chevron.left",221,153,15)
t("备忘录",263,153,14,sec,.medium);hr(71,178,666)
t("周末徒步计划",110,228,27,ink,.bold);t("周六上午 08:30   ·   北门集合",110,269,15,sec)
t("出发前",111,336,18,ink,.bold)
for (i,name) in ["下载离线地图","确认天气和路线","带上相机和充电宝","准备午餐和饮用水"].enumerated(){
let y=385+F(i)*49
if i<2 {circ(122,y,22,c(0xEFAA29));sym("checkmark",122,y,16,white,.bold)}
else {rect(112,y-10,20,20,10,.clear,c(0xC2C8D6),1.6)}
t(name,149,y,16,i<2 ? sec:ink)}
func photo(_ x:F,_ y:F,_ scale:F){
move(x,y,scale){shadow(0.19,25,10){rect(0,0,406,476,16,white)}
dots(24,24);center("山间湖泊.png",203,24,14,ink,.semibold)
sky(10,46,386,420)}}
if state==0{photo(536,149,1)}
else{photo(536,149,1);photo(725,370,0.66)}
if state==1{return}
rect(0,0,1020,720,0,c(0,0.09))
let on=state==2
let color=on ? c(0xFF920D):blue
let r=on ? R(x:725,y:370,width:268,height:314):R(x:536,y:149,width:406,height:476)
rect(r.minX,r.minY,r.width,r.height,14,color.withAlphaComponent(0.12),color,4)
rect(377,47,266,38,19,c(0,0.82))
center((on ? "点击取消置顶" : "点击置顶")+"    ·    Esc 或右键取消",510,66,14,white,.semibold)
shadow(0.32,4,2){sym("plus",r.midX,r.midY,29,white,.bold)}
sym("plus",r.midX,r.midY,26,ink,.medium)
}
