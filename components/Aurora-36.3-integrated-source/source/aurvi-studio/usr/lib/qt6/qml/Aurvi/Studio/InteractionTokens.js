.pragma library
var original=["#40FFA6","#4DD8FF","#A666FF","#FF66D9"]
var hoverMs=250
var pressMs=120
function rgb(v){return typeof v==="string"&&v.length===7&&/^#[0-9a-fA-F]{6}$/.test(v)}
function colors(row) {
    if(!row||typeof row!=="object")return null
    var keys=Object.keys(row)
    if(!keys.length)return []
    if(keys.length===1&&row.style==="aurora")return original.slice()
    if(keys.length===1&&row.style==="white")return Array(4).fill("#f0faff")
    if(keys.length===1&&row.style==="discreet")return Array(4).fill("#858993")
    if(keys.length!==2)return null
    if(row.style==="custom-solid"&&rgb(row.color))return Array(4).fill(row.color)
    if(row.style==="custom-gradient"&&row.colors&&typeof row.colors==="object"&&row.colors.length===4){
        var c=Array.from(row.colors);if(c.every(rgb))return c
    }
    return null
}
function motion(row){
    if(!row||typeof row!=="object")return null
    var keys=Object.keys(row),out={}
    for(var i=0;i<keys.length;i++){
        var k=keys[i],v=row[k]
        if(typeof v!=="number"||!Number.isFinite(v)||!(k==="rimOpacity"&&v>=0.4&&v<=1.0||k==="speed"&&v>=0.75&&v<=1.5))return null
        out[k]=v
    }
    return out
}
function resolve(g,o,mg,mo){
    var gc=colors(g),oc=colors(o),gm=motion(mg),om=motion(mo)
    var source={color:"original",rimOpacity:"original",speed:"original"}
    var c=original.slice()
    if(gc===null)source.color="invalid"
    else if(gc.length){c=gc;source.color="general"}
    if(oc===null){c=original.slice();source.color="invalid"}
    else if(oc.length){c=oc;source.color="override"}
    var out={colors:c,rimOpacity:1,speed:1,source:source,valid:gc!==null&&oc!==null&&gm!==null&&om!==null}
    for(var i=0;i<2;i++){
        var k=["rimOpacity","speed"][i]
        if(gm===null)source[k]="invalid"
        else if(Object.prototype.hasOwnProperty.call(gm,k)){out[k]=gm[k];source[k]="general"}
        if(om===null){out[k]=1;source[k]="invalid"}
        else if(Object.prototype.hasOwnProperty.call(om,k)){out[k]=om[k];source[k]="override"}
    }
    return out
}
function duration(ms,speed){return Math.max(0,Math.round(ms/(typeof speed==="number"&&speed>=0.75&&speed<=1.5?speed:1)))}
function rimSpec(spec){
    var out={colors:original.slice(),rimOpacity:1,speed:1}
    if(typeof spec==="string")spec={style:spec}
    if(!spec||typeof spec!=="object")return out
    if(spec.style){var legacy=colors(spec);if(legacy&&legacy.length)out.colors=legacy;return out}
    if(spec.colors&&spec.colors.length===4&&Array.from(spec.colors).every(rgb))out.colors=Array.from(spec.colors)
    if(typeof spec.rimOpacity==="number"&&spec.rimOpacity>=0.4&&spec.rimOpacity<=1)out.rimOpacity=spec.rimOpacity
    if(typeof spec.speed==="number"&&spec.speed>=0.75&&spec.speed<=1.5)out.speed=spec.speed
    return out
}
