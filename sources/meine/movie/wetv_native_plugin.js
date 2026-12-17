!function(t,e){"object"==typeof exports?module.exports=exports=e():"function"==typeof define&&define.amd?define([],e):t.CryptoJS=e()}(this,function(){var h,t,e,r,i,n,f,o,s,c,a,l,d,m,x,b,H,z,A,u,p,_,v,y,g,B,w,k,S,C,D,E,R,M,F,P,W,O,I,U,K,X,L,j,N,T,q,Z,V,G,J,$,Q,Y,tt,et,rt,it,nt,ot,st,ct,at,ht,lt,ft,dt,ut,pt,_t,vt,yt,gt,Bt,wt,kt,St,bt=bt||function(l){var t;if("undefined"!=typeof window&&window.crypto&&(t=window.crypto),!t&&"undefined"!=typeof window&&window.msCrypto&&(t=window.msCrypto),!t&&"undefined"!=typeof global&&global.crypto&&(t=global.crypto),!t&&"function"==typeof require)try{t=require("crypto")}catch(t){}function i(){if(t){if("function"==typeof t.getRandomValues)try{return t.getRandomValues(new Uint32Array(1))[0]}catch(t){}if("function"==typeof t.randomBytes)try{return t.randomBytes(4).readInt32LE()}catch(t){}}throw new Error("Native crypto module could not be used to get secure random number.")}var r=Object.create||function(t){var e;return n.prototype=t,e=new n,n.prototype=null,e};function n(){}var e={},o=e.lib={},s=o.Base={extend:function(t){var e=r(this);return t&&e.mixIn(t),e.hasOwnProperty("init")&&this.init!==e.init||(e.init=function(){e.$super.init.apply(this,arguments)}),(e.init.prototype=e).$super=this,e},create:function(){var t=this.extend();return t.init.apply(t,arguments),t},init:function(){},mixIn:function(t){for(var e in t)t.hasOwnProperty(e)&&(this[e]=t[e]);t.hasOwnProperty("toString")&&(this.toString=t.toString)},clone:function(){return this.init.prototype.extend(this)}},f=o.WordArray=s.extend({init:function(t,e){t=this.words=t||[],this.sigBytes=null!=e?e:4*t.length},toString:function(t){return(t||a).stringify(this)},concat:function(t){var e=this.words,r=t.words,i=this.sigBytes,n=t.sigBytes;if(this.clamp(),i%4)for(var o=0;o<n;o++){var s=r[o>>>2]>>>24-o%4*8&255;e[i+o>>>2]|=s<<24-(i+o)%4*8}else for(o=0;o<n;o+=4)e[i+o>>>2]=r[o>>>2];return this.sigBytes+=n,this},clamp:function(){var t=this.words,e=this.sigBytes;t[e>>>2]&=4294967295<<32-e%4*8,t.length=l.ceil(e/4)},clone:function(){var t=s.clone.call(this);return t.words=this.words.slice(0),t},random:function(t){for(var e=[],r=0;r<t;r+=4)e.push(i());return new f.init(e,t)}}),c=e.enc={},a=c.Hex={stringify:function(t){for(var e=t.words,r=t.sigBytes,i=[],n=0;n<r;n++){var o=e[n>>>2]>>>24-n%4*8&255;i.push((o>>>4).toString(16)),i.push((15&o).toString(16))}return i.join("")},parse:function(t){for(var e=t.length,r=[],i=0;i<e;i+=2)r[i>>>3]|=parseInt(t.substr(i,2),16)<<24-i%8*4;return new f.init(r,e/2)}},h=c.Latin1={stringify:function(t){for(var e=t.words,r=t.sigBytes,i=[],n=0;n<r;n++){var o=e[n>>>2]>>>24-n%4*8&255;i.push(String.fromCharCode(o))}return i.join("")},parse:function(t){for(var e=t.length,r=[],i=0;i<e;i++)r[i>>>2]|=(255&t.charCodeAt(i))<<24-i%4*8;return new f.init(r,e)}},d=c.Utf8={stringify:function(t){try{return decodeURIComponent(escape(h.stringify(t)))}catch(t){throw new Error("Malformed UTF-8 data")}},parse:function(t){return h.parse(unescape(encodeURIComponent(t)))}},u=o.BufferedBlockAlgorithm=s.extend({reset:function(){this._data=new f.init,this._nDataBytes=0},_append:function(t){"string"==typeof t&&(t=d.parse(t)),this._data.concat(t),this._nDataBytes+=t.sigBytes},_process:function(t){var e,r=this._data,i=r.words,n=r.sigBytes,o=this.blockSize,s=n/(4*o),c=(s=t?l.ceil(s):l.max((0|s)-this._minBufferSize,0))*o,a=l.min(4*c,n);if(c){for(var h=0;h<c;h+=o)this._doProcessBlock(i,h);e=i.splice(0,c),r.sigBytes-=a}return new f.init(e,a)},clone:function(){var t=s.clone.call(this);return t._data=this._data.clone(),t},_minBufferSize:0}),p=(o.Hasher=u.extend({cfg:s.extend(),init:function(t){this.cfg=this.cfg.extend(t),this.reset()},reset:function(){u.reset.call(this),this._doReset()},update:function(t){return this._append(t),this._process(),this},finalize:function(t){return t&&this._append(t),this._doFinalize()},blockSize:16,_createHelper:function(r){return function(t,e){return new r.init(e).finalize(t)}},_createHmacHelper:function(r){return function(t,e){return new p.HMAC.init(r,e).finalize(t)}}}),e.algo={});return e}(Math);function mt(t,e,r){return t^e^r}function xt(t,e,r){return t&e|~t&r}function Ht(t,e,r){return(t|~e)^r}function zt(t,e,r){return t&r|e&~r}function At(t,e,r){return t^(e|~r)}function Ct(t,e){return t<<e|t>>>32-e}function Dt(t,e,r,i){var n,o=this._iv;o?(n=o.slice(0),this._iv=void 0):n=this._prevBlock,i.encryptBlock(n,0);for(var s=0;s<r;s++)t[e+s]^=n[s]}function Et(t){if(255==(t>>24&255)){var e=t>>16&255,r=t>>8&255,i=255&t;255===e?(e=0,255===r?(r=0,255===i?i=0:++i):++r):++e,t=0,t+=e<<16,t+=r<<8,t+=i}else t+=1<<24;return t}function Rt(){for(var t=this._X,e=this._C,r=0;r<8;r++)ft[r]=e[r];e[0]=e[0]+1295307597+this._b|0,e[1]=e[1]+3545052371+(e[0]>>>0<ft[0]>>>0?1:0)|0,e[2]=e[2]+886263092+(e[1]>>>0<ft[1]>>>0?1:0)|0,e[3]=e[3]+1295307597+(e[2]>>>0<ft[2]>>>0?1:0)|0,e[4]=e[4]+3545052371+(e[3]>>>0<ft[3]>>>0?1:0)|0,e[5]=e[5]+886263092+(e[4]>>>0<ft[4]>>>0?1:0)|0,e[6]=e[6]+1295307597+(e[5]>>>0<ft[5]>>>0?1:0)|0,e[7]=e[7]+3545052371+(e[6]>>>0<ft[6]>>>0?1:0)|0,this._b=e[7]>>>0<ft[7]>>>0?1:0;for(r=0;r<8;r++){var i=t[r]+e[r],n=65535&i,o=i>>>16,s=((n*n>>>17)+n*o>>>15)+o*o,c=((4294901760&i)*i|0)+((65535&i)*i|0);dt[r]=s^c}t[0]=dt[0]+(dt[7]<<16|dt[7]>>>16)+(dt[6]<<16|dt[6]>>>16)|0,t[1]=dt[1]+(dt[0]<<8|dt[0]>>>24)+dt[7]|0,t[2]=dt[2]+(dt[1]<<16|dt[1]>>>16)+(dt[0]<<16|dt[0]>>>16)|0,t[3]=dt[3]+(dt[2]<<8|dt[2]>>>24)+dt[1]|0,t[4]=dt[4]+(dt[3]<<16|dt[3]>>>16)+(dt[2]<<16|dt[2]>>>16)|0,t[5]=dt[5]+(dt[4]<<8|dt[4]>>>24)+dt[3]|0,t[6]=dt[6]+(dt[5]<<16|dt[5]>>>16)+(dt[4]<<16|dt[4]>>>16)|0,t[7]=dt[7]+(dt[6]<<8|dt[6]>>>24)+dt[5]|0}function Mt(){for(var t=this._X,e=this._C,r=0;r<8;r++)wt[r]=e[r];e[0]=e[0]+1295307597+this._b|0,e[1]=e[1]+3545052371+(e[0]>>>0<wt[0]>>>0?1:0)|0,e[2]=e[2]+886263092+(e[1]>>>0<wt[1]>>>0?1:0)|0,e[3]=e[3]+1295307597+(e[2]>>>0<wt[2]>>>0?1:0)|0,e[4]=e[4]+3545052371+(e[3]>>>0<wt[3]>>>0?1:0)|0,e[5]=e[5]+886263092+(e[4]>>>0<wt[4]>>>0?1:0)|0,e[6]=e[6]+1295307597+(e[5]>>>0<wt[5]>>>0?1:0)|0,e[7]=e[7]+3545052371+(e[6]>>>0<wt[6]>>>0?1:0)|0,this._b=e[7]>>>0<wt[7]>>>0?1:0;for(r=0;r<8;r++){var i=t[r]+e[r],n=65535&i,o=i>>>16,s=((n*n>>>17)+n*o>>>15)+o*o,c=((4294901760&i)*i|0)+((65535&i)*i|0);kt[r]=s^c}t[0]=kt[0]+(kt[7]<<16|kt[7]>>>16)+(kt[6]<<16|kt[6]>>>16)|0,t[1]=kt[1]+(kt[0]<<8|kt[0]>>>24)+kt[7]|0,t[2]=kt[2]+(kt[1]<<16|kt[1]>>>16)+(kt[0]<<16|kt[0]>>>16)|0,t[3]=kt[3]+(kt[2]<<8|kt[2]>>>24)+kt[1]|0,t[4]=kt[4]+(kt[3]<<16|kt[3]>>>16)+(kt[2]<<16|kt[2]>>>16)|0,t[5]=kt[5]+(kt[4]<<8|kt[4]>>>24)+kt[3]|0,t[6]=kt[6]+(kt[5]<<16|kt[5]>>>16)+(kt[4]<<16|kt[4]>>>16)|0,t[7]=kt[7]+(kt[6]<<8|kt[6]>>>24)+kt[5]|0}return h=bt.lib.WordArray,bt.enc.Base64={stringify:function(t){var e=t.words,r=t.sigBytes,i=this._map;t.clamp();for(var n=[],o=0;o<r;o+=3)for(var s=(e[o>>>2]>>>24-o%4*8&255)<<16|(e[o+1>>>2]>>>24-(o+1)%4*8&255)<<8|e[o+2>>>2]>>>24-(o+2)%4*8&255,c=0;c<4&&o+.75*c<r;c++)n.push(i.charAt(s>>>6*(3-c)&63));var a=i.charAt(64);if(a)for(;n.length%4;)n.push(a);return n.join("")},parse:function(t){var e=t.length,r=this._map,i=this._reverseMap;if(!i){i=this._reverseMap=[];for(var n=0;n<r.length;n++)i[r.charCodeAt(n)]=n}var o=r.charAt(64);if(o){var s=t.indexOf(o);-1!==s&&(e=s)}return function(t,e,r){for(var i=[],n=0,o=0;o<e;o++)if(o%4){var s=r[t.charCodeAt(o-1)]<<o%4*2,c=r[t.charCodeAt(o)]>>>6-o%4*2,a=s|c;i[n>>>2]|=a<<24-n%4*8,n++}return h.create(i,n)}(t,e,i)},_map:"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/="},function(l){var t=bt,e=t.lib,r=e.WordArray,i=e.Hasher,n=t.algo,H=[];!function(){for(var t=0;t<64;t++)H[t]=4294967296*l.abs(l.sin(t+1))|0}();var o=n.MD5=i.extend({_doReset:function(){this._hash=new r.init([1732584193,4023233417,2562383102,271733878])},_doProcessBlock:function(t,e){for(var r=0;r<16;r++){var i=e+r,n=t[i];t[i]=16711935&(n<<8|n>>>24)|4278255360&(n<<24|n>>>8)}var o=this._hash.words,s=t[e+0],c=t[e+1],a=t[e+2],h=t[e+3],l=t[e+4],f=t[e+5],d=t[e+6],u=t[e+7],p=t[e+8],_=t[e+9],v=t[e+10],y=t[e+11],g=t[e+12],B=t[e+13],w=t[e+14],k=t[e+15],S=o[0],m=o[1],x=o[2],b=o[3];S=z(S,m,x,b,s,7,H[0]),b=z(b,S,m,x,c,12,H[1]),x=z(x,b,S,m,a,17,H[2]),m=z(m,x,b,S,h,22,H[3]),S=z(S,m,x,b,l,7,H[4]),b=z(b,S,m,x,f,12,H[5]),x=z(x,b,S,m,d,17,H[6]),m=z(m,x,b,S,u,22,H[7]),S=z(S,m,x,b,p,7,H[8]),b=z(b,S,m,x,_,12,H[9]),x=z(x,b,S,m,v,17,H[10]),m=z(m,x,b,S,y,22,H[11]),S=z(S,m,x,b,g,7,H[12]),b=z(b,S,m,x,B,12,H[13]),x=z(x,b,S,m,w,17,H[14]),S=A(S,m=z(m,x,b,S,k,22,H[15]),x,b,c,5,H[16]),b=A(b,S,m,x,d,9,H[17]),x=A(x,b,S,m,y,14,H[18]),m=A(m,x,b,S,s,20,H[19]),S=A(S,m,x,b,f,5,H[20]),b=A(b,S,m,x,v,9,H[21]),x=A(x,b,S,m,k,14,H[22]),m=A(m,x,b,S,l,20,H[23]),S=A(S,m,x,b,_,5,H[24]),b=A(b,S,m,x,w,9,H[25]),x=A(x,b,S,m,h,14,H[26]),m=A(m,x,b,S,p,20,H[27]),S=A(S,m,x,b,B,5,H[28]),b=A(b,S,m,x,a,9,H[29]),x=A(x,b,S,m,u,14,H[30]),S=C(S,m=A(m,x,b,S,g,20,H[31]),x,b,f,4,H[32]),b=C(b,S,m,x,p,11,H[33]),x=C(x,b,S,m,y,16,H[34]),m=C(m,x,b,S,w,23,H[35]),S=C(S,m,x,b,c,4,H[36]),b=C(b,S,m,x,l,11,H[37]),x=C(x,b,S,m,u,16,H[38]),m=C(m,x,b,S,v,23,H[39]),S=C(S,m,x,b,B,4,H[40]),b=C(b,S,m,x,s,11,H[41]),x=C(x,b,S,m,h,16,H[42]),m=C(m,x,b,S,d,23,H[43]),S=C(S,m,x,b,_,4,H[44]),b=C(b,S,m,x,g,11,H[45]),x=C(x,b,S,m,k,16,H[46]),S=D(S,m=C(m,x,b,S,a,23,H[47]),x,b,s,6,H[48]),b=D(b,S,m,x,u,10,H[49]),x=D(x,b,S,m,w,15,H[50]),m=D(m,x,b,S,f,21,H[51]),S=D(S,m,x,b,g,6,H[52]),b=D(b,S,m,x,h,10,H[53]),x=D(x,b,S,m,v,15,H[54]),m=D(m,x,b,S,c,21,H[55]),S=D(S,m,x,b,p,6,H[56]),b=D(b,S,m,x,k,10,H[57]),x=D(x,b,S,m,d,15,H[58]),m=D(m,x,b,S,B,21,H[59]),S=D(S,m,x,b,l,6,H[60]),b=D(b,S,m,x,y,10,H[61]),x=D(x,b,S,m,a,15,H[62]),m=D(m,x,b,S,_,21,H[63]),o[0]=o[0]+S|0,o[1]=o[1]+m|0,o[2]=o[2]+x|0,o[3]=o[3]+b|0},_doFinalize:function(){var t=this._data,e=t.words,r=8*this._nDataBytes,i=8*t.sigBytes;e[i>>>5]|=128<<24-i%32;var n=l.floor(r/4294967296),o=r;e[15+(64+i>>>9<<4)]=16711935&(n<<8|n>>>24)|4278255360&(n<<24|n>>>8),e[14+(64+i>>>9<<4)]=16711935&(o<<8|o>>>24)|4278255360&(o<<24|o>>>8),t.sigBytes=4*(e.length+1),this._process();for(var s=this._hash,c=s.words,a=0;a<4;a++){var h=c[a];c[a]=16711935&(h<<8|h>>>24)|4278255360&(h<<24|h>>>8)}return s},clone:function(){var t=i.clone.call(this);return t._hash=this._hash.clone(),t}});function z(t,e,r,i,n,o,s){var c=t+(e&r|~e&i)+n+s;return(c<<o|c>>>32-o)+e}function A(t,e,r,i,n,o,s){var c=t+(e&i|r&~i)+n+s;return(c<<o|c>>>32-o)+e}function C(t,e,r,i,n,o,s){var c=t+(e^r^i)+n+s;return(c<<o|c>>>32-o)+e}function D(t,e,r,i,n,o,s){var c=t+(r^(e|~i))+n+s;return(c<<o|c>>>32-o)+e}t.MD5=i._createHelper(o),t.HmacMD5=i._createHmacHelper(o)}(Math),e=(t=bt).lib,r=e.WordArray,i=e.Hasher,n=t.algo,f=[],o=n.SHA1=i.extend({_doReset:function(){this._hash=new r.init([1732584193,4023233417,2562383102,271733878,3285377520])},_doProcessBlock:function(t,e){for(var r=this._hash.words,i=r[0],n=r[1],o=r[2],s=r[3],c=r[4],a=0;a<80;a++){if(a<16)f[a]=0|t[e+a];else{var h=f[a-3]^f[a-8]^f[a-14]^f[a-16];f[a]=h<<1|h>>>31}var l=(i<<5|i>>>27)+c+f[a];l+=a<20?1518500249+(n&o|~n&s):a<40?1859775393+(n^o^s):a<60?(n&o|n&s|o&s)-1894007588:(n^o^s)-899497514,c=s,s=o,o=n<<30|n>>>2,n=i,i=l}r[0]=r[0]+i|0,r[1]=r[1]+n|0,r[2]=r[2]+o|0,r[3]=r[3]+s|0,r[4]=r[4]+c|0},_doFinalize:function(){var t=this._data,e=t.words,r=8*this._nDataBytes,i=8*t.sigBytes;return e[i>>>5]|=128<<24-i%32,e[14+(64+i>>>9<<4)]=Math.floor(r/4294967296),e[15+(64+i>>>9<<4)]=r,t.sigBytes=4*e.length,this._process(),this._hash},clone:function(){var t=i.clone.call(this);return t._hash=this._hash.clone(),t}}),t.SHA1=i._createHelper(o),t.HmacSHA1=i._createHmacHelper(o),function(n){var t=bt,e=t.lib,r=e.WordArray,i=e.Hasher,o=t.algo,s=[],B=[];!function(){function t(t){for(var e=n.sqrt(t),r=2;r<=e;r++)if(!(t%r))return;return 1}function e(t){return 4294967296*(t-(0|t))|0}for(var r=2,i=0;i<64;)t(r)&&(i<8&&(s[i]=e(n.pow(r,.5))),B[i]=e(n.pow(r,1/3)),i++),r++}();var w=[],c=o.SHA256=i.extend({_doReset:function(){this._hash=new r.init(s.slice(0))},_doProcessBlock:function(t,e){for(var r=this._hash.words,i=r[0],n=r[1],o=r[2],s=r[3],c=r[4],a=r[5],h=r[6],l=r[7],f=0;f<64;f++){if(f<16)w[f]=0|t[e+f];else{var d=w[f-15],u=(d<<25|d>>>7)^(d<<14|d>>>18)^d>>>3,p=w[f-2],_=(p<<15|p>>>17)^(p<<13|p>>>19)^p>>>10;w[f]=u+w[f-7]+_+w[f-16]}var v=i&n^i&o^n&o,y=(i<<30|i>>>2)^(i<<19|i>>>13)^(i<<10|i>>>22),g=l+((c<<26|c>>>6)^(c<<21|c>>>11)^(c<<7|c>>>25))+(c&a^~c&h)+B[f]+w[f];l=h,h=a,a=c,c=s+g|0,s=o,o=n,n=i,i=g+(y+v)|0}r[0]=r[0]+i|0,r[1]=r[1]+n|0,r[2]=r[2]+o|0,r[3]=r[3]+s|0,r[4]=r[4]+c|0,r[5]=r[5]+a|0,r[6]=r[6]+h|0,r[7]=r[7]+l|0},_doFinalize:function(){var t=this._data,e=t.words,r=8*this._nDataBytes,i=8*t.sigBytes;return e[i>>>5]|=128<<24-i%32,e[14+(64+i>>>9<<4)]=n.floor(r/4294967296),e[15+(64+i>>>9<<4)]=r,t.sigBytes=4*e.length,this._process(),this._hash},clone:function(){var t=i.clone.call(this);return t._hash=this._hash.clone(),t}});t.SHA256=i._createHelper(c),t.HmacSHA256=i._createHmacHelper(c)}(Math),function(){var n=bt.lib.WordArray,t=bt.enc;t.Utf16=t.Utf16BE={stringify:function(t){for(var e=t.words,r=t.sigBytes,i=[],n=0;n<r;n+=2){var o=e[n>>>2]>>>16-n%4*8&65535;i.push(String.fromCharCode(o))}return i.join("")},parse:function(t){for(var e=t.length,r=[],i=0;i<e;i++)r[i>>>1]|=t.charCodeAt(i)<<16-i%2*16;return n.create(r,2*e)}};function s(t){return t<<8&4278255360|t>>>8&16711935}t.Utf16LE={stringify:function(t){for(var e=t.words,r=t.sigBytes,i=[],n=0;n<r;n+=2){var o=s(e[n>>>2]>>>16-n%4*8&65535);i.push(String.fromCharCode(o))}return i.join("")},parse:function(t){for(var e=t.length,r=[],i=0;i<e;i++)r[i>>>1]|=s(t.charCodeAt(i)<<16-i%2*16);return n.create(r,2*e)}}}(),function(){if("function"==typeof ArrayBuffer){var t=bt.lib.WordArray,n=t.init;(t.init=function(t){if(t instanceof ArrayBuffer&&(t=new Uint8Array(t)),(t instanceof Int8Array||"undefined"!=typeof Uint8ClampedArray&&t instanceof Uint8ClampedArray||t instanceof Int16Array||t instanceof Uint16Array||t instanceof Int32Array||t instanceof Uint32Array||t instanceof Float32Array||t instanceof Float64Array)&&(t=new Uint8Array(t.buffer,t.byteOffset,t.byteLength)),t instanceof Uint8Array){for(var e=t.byteLength,r=[],i=0;i<e;i++)r[i>>>2]|=t[i]<<24-i%4*8;n.call(this,r,e)}else n.apply(this,arguments)}).prototype=t}}(),Math,c=(s=bt).lib,a=c.WordArray,l=c.Hasher,d=s.algo,m=a.create([0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,7,4,13,1,10,6,15,3,12,0,9,5,2,14,11,8,3,10,14,4,9,15,8,1,2,7,0,6,13,11,5,12,1,9,11,10,0,8,12,4,13,3,7,15,14,5,6,2,4,0,5,9,7,12,2,10,14,1,3,8,11,6,15,13]),x=a.create([5,14,7,0,9,2,11,4,13,6,15,8,1,10,3,12,6,11,3,7,0,13,5,10,14,15,8,12,4,9,1,2,15,5,1,3,7,14,6,9,11,8,12,2,10,0,4,13,8,6,4,1,3,11,15,0,5,12,2,13,9,7,10,14,12,15,10,4,1,5,8,7,6,2,13,14,0,3,9,11]),b=a.create([11,14,15,12,5,8,7,9,11,13,14,15,6,7,9,8,7,6,8,13,11,9,7,15,7,12,15,9,11,7,13,12,11,13,6,7,14,9,13,15,14,8,13,6,5,12,7,5,11,12,14,15,14,15,9,8,9,14,5,6,8,6,5,12,9,15,5,11,6,8,13,12,5,12,13,14,11,8,5,6]),H=a.create([8,9,9,11,13,15,15,5,7,7,8,11,14,14,12,6,9,13,15,7,12,8,9,11,7,7,12,7,6,15,13,11,9,7,15,11,8,6,6,14,12,13,5,14,13,13,7,5,15,5,8,11,14,14,6,14,6,9,12,9,12,5,15,8,8,5,12,9,12,5,14,6,8,13,6,5,15,13,11,11]),z=a.create([0,1518500249,1859775393,2400959708,2840853838]),A=a.create([1352829926,1548603684,1836072691,2053994217,0]),u=d.RIPEMD160=l.extend({_doReset:function(){this._hash=a.create([1732584193,4023233417,2562383102,271733878,3285377520])},_doProcessBlock:function(t,e){for(var r=0;r<16;r++){var i=e+r,n=t[i];t[i]=16711935&(n<<8|n>>>24)|4278255360&(n<<24|n>>>8)}var o,s,c,a,h,l,f,d,u,p,_,v=this._hash.words,y=z.words,g=A.words,B=m.words,w=x.words,k=b.words,S=H.words;l=o=v[0],f=s=v[1],d=c=v[2],u=a=v[3],p=h=v[4];for(r=0;r<80;r+=1)_=o+t[e+B[r]]|0,_+=r<16?mt(s,c,a)+y[0]:r<32?xt(s,c,a)+y[1]:r<48?Ht(s,c,a)+y[2]:r<64?zt(s,c,a)+y[3]:At(s,c,a)+y[4],_=(_=Ct(_|=0,k[r]))+h|0,o=h,h=a,a=Ct(c,10),c=s,s=_,_=l+t[e+w[r]]|0,_+=r<16?At(f,d,u)+g[0]:r<32?zt(f,d,u)+g[1]:r<48?Ht(f,d,u)+g[2]:r<64?xt(f,d,u)+g[3]:mt(f,d,u)+g[4],_=(_=Ct(_|=0,S[r]))+p|0,l=p,p=u,u=Ct(d,10),d=f,f=_;_=v[1]+c+u|0,v[1]=v[2]+a+p|0,v[2]=v[3]+h+l|0,v[3]=v[4]+o+f|0,v[4]=v[0]+s+d|0,v[0]=_},_doFinalize:function(){var t=this._data,e=t.words,r=8*this._nDataBytes,i=8*t.sigBytes;e[i>>>5]|=128<<24-i%32,e[14+(64+i>>>9<<4)]=16711935&(r<<8|r>>>24)|4278255360&(r<<24|r>>>8),t.sigBytes=4*(e.length+1),this._process();for(var n=this._hash,o=n.words,s=0;s<5;s++){var c=o[s];o[s]=16711935&(c<<8|c>>>24)|4278255360&(c<<24|c>>>8)}return n},clone:function(){var t=l.clone.call(this);return t._hash=this._hash.clone(),t}}),s.RIPEMD160=l._createHelper(u),s.HmacRIPEMD160=l._createHmacHelper(u),p=bt.lib.Base,_=bt.enc.Utf8,bt.algo.HMAC=p.extend({init:function(t,e){t=this._hasher=new t.init,"string"==typeof e&&(e=_.parse(e));var r=t.blockSize,i=4*r;e.sigBytes>i&&(e=t.finalize(e)),e.clamp();for(var n=this._oKey=e.clone(),o=this._iKey=e.clone(),s=n.words,c=o.words,a=0;a<r;a++)s[a]^=1549556828,c[a]^=909522486;n.sigBytes=o.sigBytes=i,this.reset()},reset:function(){var t=this._hasher;t.reset(),t.update(this._iKey)},update:function(t){return this._hasher.update(t),this},finalize:function(t){var e=this._hasher,r=e.finalize(t);return e.reset(),e.finalize(this._oKey.clone().concat(r))}}),y=(v=bt).lib,g=y.Base,B=y.WordArray,w=v.algo,k=w.SHA1,S=w.HMAC,C=w.PBKDF2=g.extend({cfg:g.extend({keySize:4,hasher:k,iterations:1}),init:function(t){this.cfg=this.cfg.extend(t)},compute:function(t,e){for(var r=this.cfg,i=S.create(r.hasher,t),n=B.create(),o=B.create([1]),s=n.words,c=o.words,a=r.keySize,h=r.iterations;s.length<a;){var l=i.update(e).finalize(o);i.reset();for(var f=l.words,d=f.length,u=l,p=1;p<h;p++){u=i.finalize(u),i.reset();for(var _=u.words,v=0;v<d;v++)f[v]^=_[v]}n.concat(l),c[0]++}return n.sigBytes=4*a,n}}),v.PBKDF2=function(t,e,r){return C.create(r).compute(t,e)},E=(D=bt).lib,R=E.Base,M=E.WordArray,F=D.algo,P=F.MD5,W=F.EvpKDF=R.extend({cfg:R.extend({keySize:4,hasher:P,iterations:1}),init:function(t){this.cfg=this.cfg.extend(t)},compute:function(t,e){for(var r,i=this.cfg,n=i.hasher.create(),o=M.create(),s=o.words,c=i.keySize,a=i.iterations;s.length<c;){r&&n.update(r),r=n.update(t).finalize(e),n.reset();for(var h=1;h<a;h++)r=n.finalize(r),n.reset();o.concat(r)}return o.sigBytes=4*c,o}}),D.EvpKDF=function(t,e,r){return W.create(r).compute(t,e)},I=(O=bt).lib.WordArray,U=O.algo,K=U.SHA256,X=U.SHA224=K.extend({_doReset:function(){this._hash=new I.init([3238371032,914150663,812702999,4144912697,4290775857,1750603025,1694076839,3204075428])},_doFinalize:function(){var t=K._doFinalize.call(this);return t.sigBytes-=4,t}}),O.SHA224=K._createHelper(X),O.HmacSHA224=K._createHmacHelper(X),L=bt.lib,j=L.Base,N=L.WordArray,(T=bt.x64={}).Word=j.extend({init:function(t,e){this.high=t,this.low=e}}),T.WordArray=j.extend({init:function(t,e){t=this.words=t||[],this.sigBytes=null!=e?e:8*t.length},toX32:function(){for(var t=this.words,e=t.length,r=[],i=0;i<e;i++){var n=t[i];r.push(n.high),r.push(n.low)}return N.create(r,this.sigBytes)},clone:function(){for(var t=j.clone.call(this),e=t.words=this.words.slice(0),r=e.length,i=0;i<r;i++)e[i]=e[i].clone();return t}}),function(d){var t=bt,e=t.lib,u=e.WordArray,i=e.Hasher,l=t.x64.Word,r=t.algo,C=[],D=[],E=[];!function(){for(var t=1,e=0,r=0;r<24;r++){C[t+5*e]=(r+1)*(r+2)/2%64;var i=(2*t+3*e)%5;t=e%5,e=i}for(t=0;t<5;t++)for(e=0;e<5;e++)D[t+5*e]=e+(2*t+3*e)%5*5;for(var n=1,o=0;o<24;o++){for(var s=0,c=0,a=0;a<7;a++){if(1&n){var h=(1<<a)-1;h<32?c^=1<<h:s^=1<<h-32}128&n?n=n<<1^113:n<<=1}E[o]=l.create(s,c)}}();var R=[];!function(){for(var t=0;t<25;t++)R[t]=l.create()}();var n=r.SHA3=i.extend({cfg:i.cfg.extend({outputLength:512}),_doReset:function(){for(var t=this._state=[],e=0;e<25;e++)t[e]=new l.init;this.blockSize=(1600-2*this.cfg.outputLength)/32},_doProcessBlock:function(t,e){for(var r=this._state,i=this.blockSize/2,n=0;n<i;n++){var o=t[e+2*n],s=t[e+2*n+1];o=16711935&(o<<8|o>>>24)|4278255360&(o<<24|o>>>8),s=16711935&(s<<8|s>>>24)|4278255360&(s<<24|s>>>8),(x=r[n]).high^=s,x.low^=o}for(var c=0;c<24;c++){for(var a=0;a<5;a++){for(var h=0,l=0,f=0;f<5;f++){h^=(x=r[a+5*f]).high,l^=x.low}var d=R[a];d.high=h,d.low=l}for(a=0;a<5;a++){var u=R[(a+4)%5],p=R[(a+1)%5],_=p.high,v=p.low;for(h=u.high^(_<<1|v>>>31),l=u.low^(v<<1|_>>>31),f=0;f<5;f++){(x=r[a+5*f]).high^=h,x.low^=l}}for(var y=1;y<25;y++){var g=(x=r[y]).high,B=x.low,w=C[y];l=w<32?(h=g<<w|B>>>32-w,B<<w|g>>>32-w):(h=B<<w-32|g>>>64-w,g<<w-32|B>>>64-w);var k=R[D[y]];k.high=h,k.low=l}var S=R[0],m=r[0];S.high=m.high,S.low=m.low;for(a=0;a<5;a++)for(f=0;f<5;f++){var x=r[y=a+5*f],b=R[y],H=R[(a+1)%5+5*f],z=R[(a+2)%5+5*f];x.high=b.high^~H.high&z.high,x.low=b.low^~H.low&z.low}x=r[0];var A=E[c];x.high^=A.high,x.low^=A.low}},_doFinalize:function(){var t=this._data,e=t.words,r=(this._nDataBytes,8*t.sigBytes),i=32*this.blockSize;e[r>>>5]|=1<<24-r%32,e[(d.ceil((1+r)/i)*i>>>5)-1]|=128,t.sigBytes=4*e.length,this._process();for(var n=this._state,o=this.cfg.outputLength/8,s=o/8,c=[],a=0;a<s;a++){var h=n[a],l=h.high,f=h.low;l=16711935&(l<<8|l>>>24)|4278255360&(l<<24|l>>>8),f=16711935&(f<<8|f>>>24)|4278255360&(f<<24|f>>>8),c.push(f),c.push(l)}return new u.init(c,o)},clone:function(){for(var t=i.clone.call(this),e=t._state=this._state.slice(0),r=0;r<25;r++)e[r]=e[r].clone();return t}});t.SHA3=i._createHelper(n),t.HmacSHA3=i._createHmacHelper(n)}(Math),function(){var t=bt,e=t.lib.Hasher,r=t.x64,i=r.Word,n=r.WordArray,o=t.algo;function s(){return i.create.apply(i,arguments)}var mt=[s(1116352408,3609767458),s(1899447441,602891725),s(3049323471,3964484399),s(3921009573,2173295548),s(961987163,4081628472),s(1508970993,3053834265),s(2453635748,2937671579),s(2870763221,3664609560),s(3624381080,2734883394),s(310598401,1164996542),s(607225278,1323610764),s(1426881987,3590304994),s(1925078388,4068182383),s(2162078206,991336113),s(2614888103,633803317),s(3248222580,3479774868),s(3835390401,2666613458),s(4022224774,944711139),s(264347078,2341262773),s(604807628,2007800933),s(770255983,1495990901),s(1249150122,1856431235),s(1555081692,3175218132),s(1996064986,2198950837),s(2554220882,3999719339),s(2821834349,766784016),s(2952996808,2566594879),s(3210313671,3203337956),s(3336571891,1034457026),s(3584528711,2466948901),s(113926993,3758326383),s(338241895,168717936),s(666307205,1188179964),s(773529912,1546045734),s(1294757372,1522805485),s(1396182291,2643833823),s(1695183700,2343527390),s(1986661051,1014477480),s(2177026350,1206759142),s(2456956037,344077627),s(2730485921,1290863460),s(2820302411,3158454273),s(3259730800,3505952657),s(3345764771,106217008),s(3516065817,3606008344),s(3600352804,1432725776),s(4094571909,1467031594),s(275423344,851169720),s(430227734,3100823752),s(506948616,1363258195),s(659060556,3750685593),s(883997877,3785050280),s(958139571,3318307427),s(1322822218,3812723403),s(1537002063,2003034995),s(1747873779,3602036899),s(1955562222,1575990012),s(2024104815,1125592928),s(2227730452,2716904306),s(2361852424,442776044),s(2428436474,593698344),s(2756734187,3733110249),s(3204031479,2999351573),s(3329325298,3815920427),s(3391569614,3928383900),s(3515267271,566280711),s(3940187606,3454069534),s(4118630271,4000239992),s(116418474,1914138554),s(174292421,2731055270),s(289380356,3203993006),s(460393269,320620315),s(685471733,587496836),s(852142971,1086792851),s(1017036298,365543100),s(1126000580,2618297676),s(1288033470,3409855158),s(1501505948,4234509866),s(1607167915,987167468),s(1816402316,1246189591)],xt=[];!function(){for(var t=0;t<80;t++)xt[t]=s()}();var c=o.SHA512=e.extend({_doReset:function(){this._hash=new n.init([new i.init(1779033703,4089235720),new i.init(3144134277,2227873595),new i.init(1013904242,4271175723),new i.init(2773480762,1595750129),new i.init(1359893119,2917565137),new i.init(2600822924,725511199),new i.init(528734635,4215389547),new i.init(1541459225,327033209)])},_doProcessBlock:function(t,e){for(var r=this._hash.words,i=r[0],n=r[1],o=r[2],s=r[3],c=r[4],a=r[5],h=r[6],l=r[7],f=i.high,d=i.low,u=n.high,p=n.low,_=o.high,v=o.low,y=s.high,g=s.low,B=c.high,w=c.low,k=a.high,S=a.low,m=h.high,x=h.low,b=l.high,H=l.low,z=f,A=d,C=u,D=p,E=_,R=v,M=y,F=g,P=B,W=w,O=k,I=S,U=m,K=x,X=b,L=H,j=0;j<80;j++){var N,T,q=xt[j];if(j<16)T=q.high=0|t[e+2*j],N=q.low=0|t[e+2*j+1];else{var Z=xt[j-15],V=Z.high,G=Z.low,J=(V>>>1|G<<31)^(V>>>8|G<<24)^V>>>7,$=(G>>>1|V<<31)^(G>>>8|V<<24)^(G>>>7|V<<25),Q=xt[j-2],Y=Q.high,tt=Q.low,et=(Y>>>19|tt<<13)^(Y<<3|tt>>>29)^Y>>>6,rt=(tt>>>19|Y<<13)^(tt<<3|Y>>>29)^(tt>>>6|Y<<26),it=xt[j-7],nt=it.high,ot=it.low,st=xt[j-16],ct=st.high,at=st.low;T=(T=(T=J+nt+((N=$+ot)>>>0<$>>>0?1:0))+et+((N+=rt)>>>0<rt>>>0?1:0))+ct+((N+=at)>>>0<at>>>0?1:0),q.high=T,q.low=N}var ht,lt=P&O^~P&U,ft=W&I^~W&K,dt=z&C^z&E^C&E,ut=A&D^A&R^D&R,pt=(z>>>28|A<<4)^(z<<30|A>>>2)^(z<<25|A>>>7),_t=(A>>>28|z<<4)^(A<<30|z>>>2)^(A<<25|z>>>7),vt=(P>>>14|W<<18)^(P>>>18|W<<14)^(P<<23|W>>>9),yt=(W>>>14|P<<18)^(W>>>18|P<<14)^(W<<23|P>>>9),gt=mt[j],Bt=gt.high,wt=gt.low,kt=X+vt+((ht=L+yt)>>>0<L>>>0?1:0),St=_t+ut;X=U,L=K,U=O,K=I,O=P,I=W,P=M+(kt=(kt=(kt=kt+lt+((ht=ht+ft)>>>0<ft>>>0?1:0))+Bt+((ht=ht+wt)>>>0<wt>>>0?1:0))+T+((ht=ht+N)>>>0<N>>>0?1:0))+((W=F+ht|0)>>>0<F>>>0?1:0)|0,M=E,F=R,E=C,R=D,C=z,D=A,z=kt+(pt+dt+(St>>>0<_t>>>0?1:0))+((A=ht+St|0)>>>0<ht>>>0?1:0)|0}d=i.low=d+A,i.high=f+z+(d>>>0<A>>>0?1:0),p=n.low=p+D,n.high=u+C+(p>>>0<D>>>0?1:0),v=o.low=v+R,o.high=_+E+(v>>>0<R>>>0?1:0),g=s.low=g+F,s.high=y+M+(g>>>0<F>>>0?1:0),w=c.low=w+W,c.high=B+P+(w>>>0<W>>>0?1:0),S=a.low=S+I,a.high=k+O+(S>>>0<I>>>0?1:0),x=h.low=x+K,h.high=m+U+(x>>>0<K>>>0?1:0),H=l.low=H+L,l.high=b+X+(H>>>0<L>>>0?1:0)},_doFinalize:function(){var t=this._data,e=t.words,r=8*this._nDataBytes,i=8*t.sigBytes;return e[i>>>5]|=128<<24-i%32,e[30+(128+i>>>10<<5)]=Math.floor(r/4294967296),e[31+(128+i>>>10<<5)]=r,t.sigBytes=4*e.length,this._process(),this._hash.toX32()},clone:function(){var t=e.clone.call(this);return t._hash=this._hash.clone(),t},blockSize:32});t.SHA512=e._createHelper(c),t.HmacSHA512=e._createHmacHelper(c)}(),Z=(q=bt).x64,V=Z.Word,G=Z.WordArray,J=q.algo,$=J.SHA512,Q=J.SHA384=$.extend({_doReset:function(){this._hash=new G.init([new V.init(3418070365,3238371032),new V.init(1654270250,914150663),new V.init(2438529370,812702999),new V.init(355462360,4144912697),new V.init(1731405415,4290775857),new V.init(2394180231,1750603025),new V.init(3675008525,1694076839),new V.init(1203062813,3204075428)])},_doFinalize:function(){var t=$._doFinalize.call(this);return t.sigBytes-=16,t}}),q.SHA384=$._createHelper(Q),q.HmacSHA384=$._createHmacHelper(Q),bt.lib.Cipher||function(){var t=bt,e=t.lib,r=e.Base,a=e.WordArray,i=e.BufferedBlockAlgorithm,n=t.enc,o=(n.Utf8,n.Base64),s=t.algo.EvpKDF,c=e.Cipher=i.extend({cfg:r.extend(),createEncryptor:function(t,e){return this.create(this._ENC_XFORM_MODE,t,e)},createDecryptor:function(t,e){return this.create(this._DEC_XFORM_MODE,t,e)},init:function(t,e,r){this.cfg=this.cfg.extend(r),this._xformMode=t,this._key=e,this.reset()},reset:function(){i.reset.call(this),this._doReset()},process:function(t){return this._append(t),this._process()},finalize:function(t){return t&&this._append(t),this._doFinalize()},keySize:4,ivSize:4,_ENC_XFORM_MODE:1,_DEC_XFORM_MODE:2,_createHelper:function(i){return{encrypt:function(t,e,r){return h(e).encrypt(i,t,e,r)},decrypt:function(t,e,r){return h(e).decrypt(i,t,e,r)}}}});function h(t){return"string"==typeof t?w:g}e.StreamCipher=c.extend({_doFinalize:function(){return this._process(!0)},blockSize:1});var l,f=t.mode={},d=e.BlockCipherMode=r.extend({createEncryptor:function(t,e){return this.Encryptor.create(t,e)},createDecryptor:function(t,e){return this.Decryptor.create(t,e)},init:function(t,e){this._cipher=t,this._iv=e}}),u=f.CBC=((l=d.extend()).Encryptor=l.extend({processBlock:function(t,e){var r=this._cipher,i=r.blockSize;p.call(this,t,e,i),r.encryptBlock(t,e),this._prevBlock=t.slice(e,e+i)}}),l.Decryptor=l.extend({processBlock:function(t,e){var r=this._cipher,i=r.blockSize,n=t.slice(e,e+i);r.decryptBlock(t,e),p.call(this,t,e,i),this._prevBlock=n}}),l);function p(t,e,r){var i,n=this._iv;n?(i=n,this._iv=void 0):i=this._prevBlock;for(var o=0;o<r;o++)t[e+o]^=i[o]}var _=(t.pad={}).Pkcs7={pad:function(t,e){for(var r=4*e,i=r-t.sigBytes%r,n=i<<24|i<<16|i<<8|i,o=[],s=0;s<i;s+=4)o.push(n);var c=a.create(o,i);t.concat(c)},unpad:function(t){var e=255&t.words[t.sigBytes-1>>>2];t.sigBytes-=e}},v=(e.BlockCipher=c.extend({cfg:c.cfg.extend({mode:u,padding:_}),reset:function(){var t;c.reset.call(this);var e=this.cfg,r=e.iv,i=e.mode;this._xformMode==this._ENC_XFORM_MODE?t=i.createEncryptor:(t=i.createDecryptor,this._minBufferSize=1),this._mode&&this._mode.__creator==t?this._mode.init(this,r&&r.words):(this._mode=t.call(i,this,r&&r.words),this._mode.__creator=t)},_doProcessBlock:function(t,e){this._mode.processBlock(t,e)},_doFinalize:function(){var t,e=this.cfg.padding;return this._xformMode==this._ENC_XFORM_MODE?(e.pad(this._data,this.blockSize),t=this._process(!0)):(t=this._process(!0),e.unpad(t)),t},blockSize:4}),e.CipherParams=r.extend({init:function(t){this.mixIn(t)},toString:function(t){return(t||this.formatter).stringify(this)}})),y=(t.format={}).OpenSSL={stringify:function(t){var e=t.ciphertext,r=t.salt;return(r?a.create([1398893684,1701076831]).concat(r).concat(e):e).toString(o)},parse:function(t){var e,r=o.parse(t),i=r.words;return 1398893684==i[0]&&1701076831==i[1]&&(e=a.create(i.slice(2,4)),i.splice(0,4),r.sigBytes-=16),v.create({ciphertext:r,salt:e})}},g=e.SerializableCipher=r.extend({cfg:r.extend({format:y}),encrypt:function(t,e,r,i){i=this.cfg.extend(i);var n=t.createEncryptor(r,i),o=n.finalize(e),s=n.cfg;return v.create({ciphertext:o,key:r,iv:s.iv,algorithm:t,mode:s.mode,padding:s.padding,blockSize:t.blockSize,formatter:i.format})},decrypt:function(t,e,r,i){return i=this.cfg.extend(i),e=this._parse(e,i.format),t.createDecryptor(r,i).finalize(e.ciphertext)},_parse:function(t,e){return"string"==typeof t?e.parse(t,this):t}}),B=(t.kdf={}).OpenSSL={execute:function(t,e,r,i){i=i||a.random(8);var n=s.create({keySize:e+r}).compute(t,i),o=a.create(n.words.slice(e),4*r);return n.sigBytes=4*e,v.create({key:n,iv:o,salt:i})}},w=e.PasswordBasedCipher=g.extend({cfg:g.cfg.extend({kdf:B}),encrypt:function(t,e,r,i){var n=(i=this.cfg.extend(i)).kdf.execute(r,t.keySize,t.ivSize);i.iv=n.iv;var o=g.encrypt.call(this,t,e,n.key,i);return o.mixIn(n),o},decrypt:function(t,e,r,i){i=this.cfg.extend(i),e=this._parse(e,i.format);var n=i.kdf.execute(r,t.keySize,t.ivSize,e.salt);return i.iv=n.iv,g.decrypt.call(this,t,e,n.key,i)}})}(),bt.mode.CFB=((Y=bt.lib.BlockCipherMode.extend()).Encryptor=Y.extend({processBlock:function(t,e){var r=this._cipher,i=r.blockSize;Dt.call(this,t,e,i,r),this._prevBlock=t.slice(e,e+i)}}),Y.Decryptor=Y.extend({processBlock:function(t,e){var r=this._cipher,i=r.blockSize,n=t.slice(e,e+i);Dt.call(this,t,e,i,r),this._prevBlock=n}}),Y),bt.mode.ECB=((tt=bt.lib.BlockCipherMode.extend()).Encryptor=tt.extend({processBlock:function(t,e){this._cipher.encryptBlock(t,e)}}),tt.Decryptor=tt.extend({processBlock:function(t,e){this._cipher.decryptBlock(t,e)}}),tt),bt.pad.AnsiX923={pad:function(t,e){var r=t.sigBytes,i=4*e,n=i-r%i,o=r+n-1;t.clamp(),t.words[o>>>2]|=n<<24-o%4*8,t.sigBytes+=n},unpad:function(t){var e=255&t.words[t.sigBytes-1>>>2];t.sigBytes-=e}},bt.pad.Iso10126={pad:function(t,e){var r=4*e,i=r-t.sigBytes%r;t.concat(bt.lib.WordArray.random(i-1)).concat(bt.lib.WordArray.create([i<<24],1))},unpad:function(t){var e=255&t.words[t.sigBytes-1>>>2];t.sigBytes-=e}},bt.pad.Iso97971={pad:function(t,e){t.concat(bt.lib.WordArray.create([2147483648],1)),bt.pad.ZeroPadding.pad(t,e)},unpad:function(t){bt.pad.ZeroPadding.unpad(t),t.sigBytes--}},bt.mode.OFB=(et=bt.lib.BlockCipherMode.extend(),rt=et.Encryptor=et.extend({processBlock:function(t,e){var r=this._cipher,i=r.blockSize,n=this._iv,o=this._keystream;n&&(o=this._keystream=n.slice(0),this._iv=void 0),r.encryptBlock(o,0);for(var s=0;s<i;s++)t[e+s]^=o[s]}}),et.Decryptor=rt,et),bt.pad.NoPadding={pad:function(){},unpad:function(){}},it=bt.lib.CipherParams,nt=bt.enc.Hex,bt.format.Hex={stringify:function(t){return t.ciphertext.toString(nt)},parse:function(t){var e=nt.parse(t);return it.create({ciphertext:e})}},function(){var t=bt,e=t.lib.BlockCipher,r=t.algo,h=[],l=[],f=[],d=[],u=[],p=[],_=[],v=[],y=[],g=[];!function(){for(var t=[],e=0;e<256;e++)t[e]=e<128?e<<1:e<<1^283;var r=0,i=0;for(e=0;e<256;e++){var n=i^i<<1^i<<2^i<<3^i<<4;n=n>>>8^255&n^99,h[r]=n;var o=t[l[n]=r],s=t[o],c=t[s],a=257*t[n]^16843008*n;f[r]=a<<24|a>>>8,d[r]=a<<16|a>>>16,u[r]=a<<8|a>>>24,p[r]=a;a=16843009*c^65537*s^257*o^16843008*r;_[n]=a<<24|a>>>8,v[n]=a<<16|a>>>16,y[n]=a<<8|a>>>24,g[n]=a,r?(r=o^t[t[t[c^o]]],i^=t[t[i]]):r=i=1}}();var B=[0,1,2,4,8,16,32,64,128,27,54],i=r.AES=e.extend({_doReset:function(){if(!this._nRounds||this._keyPriorReset!==this._key){for(var t=this._keyPriorReset=this._key,e=t.words,r=t.sigBytes/4,i=4*(1+(this._nRounds=6+r)),n=this._keySchedule=[],o=0;o<i;o++)o<r?n[o]=e[o]:(a=n[o-1],o%r?6<r&&o%r==4&&(a=h[a>>>24]<<24|h[a>>>16&255]<<16|h[a>>>8&255]<<8|h[255&a]):(a=h[(a=a<<8|a>>>24)>>>24]<<24|h[a>>>16&255]<<16|h[a>>>8&255]<<8|h[255&a],a^=B[o/r|0]<<24),n[o]=n[o-r]^a);for(var s=this._invKeySchedule=[],c=0;c<i;c++){o=i-c;if(c%4)var a=n[o];else a=n[o-4];s[c]=c<4||o<=4?a:_[h[a>>>24]]^v[h[a>>>16&255]]^y[h[a>>>8&255]]^g[h[255&a]]}}},encryptBlock:function(t,e){this._doCryptBlock(t,e,this._keySchedule,f,d,u,p,h)},decryptBlock:function(t,e){var r=t[e+1];t[e+1]=t[e+3],t[e+3]=r,this._doCryptBlock(t,e,this._invKeySchedule,_,v,y,g,l);r=t[e+1];t[e+1]=t[e+3],t[e+3]=r},_doCryptBlock:function(t,e,r,i,n,o,s,c){for(var a=this._nRounds,h=t[e]^r[0],l=t[e+1]^r[1],f=t[e+2]^r[2],d=t[e+3]^r[3],u=4,p=1;p<a;p++){var _=i[h>>>24]^n[l>>>16&255]^o[f>>>8&255]^s[255&d]^r[u++],v=i[l>>>24]^n[f>>>16&255]^o[d>>>8&255]^s[255&h]^r[u++],y=i[f>>>24]^n[d>>>16&255]^o[h>>>8&255]^s[255&l]^r[u++],g=i[d>>>24]^n[h>>>16&255]^o[l>>>8&255]^s[255&f]^r[u++];h=_,l=v,f=y,d=g}_=(c[h>>>24]<<24|c[l>>>16&255]<<16|c[f>>>8&255]<<8|c[255&d])^r[u++],v=(c[l>>>24]<<24|c[f>>>16&255]<<16|c[d>>>8&255]<<8|c[255&h])^r[u++],y=(c[f>>>24]<<24|c[d>>>16&255]<<16|c[h>>>8&255]<<8|c[255&l])^r[u++],g=(c[d>>>24]<<24|c[h>>>16&255]<<16|c[l>>>8&255]<<8|c[255&f])^r[u++];t[e]=_,t[e+1]=v,t[e+2]=y,t[e+3]=g},keySize:8});t.AES=e._createHelper(i)}(),function(){var t=bt,e=t.lib,n=e.WordArray,r=e.BlockCipher,i=t.algo,h=[57,49,41,33,25,17,9,1,58,50,42,34,26,18,10,2,59,51,43,35,27,19,11,3,60,52,44,36,63,55,47,39,31,23,15,7,62,54,46,38,30,22,14,6,61,53,45,37,29,21,13,5,28,20,12,4],l=[14,17,11,24,1,5,3,28,15,6,21,10,23,19,12,4,26,8,16,7,27,20,13,2,41,52,31,37,47,55,30,40,51,45,33,48,44,49,39,56,34,53,46,42,50,36,29,32],f=[1,2,4,6,8,10,12,14,15,17,19,21,23,25,27,28],d=[{0:8421888,268435456:32768,536870912:8421378,805306368:2,1073741824:512,1342177280:8421890,1610612736:8389122,1879048192:8388608,2147483648:514,2415919104:8389120,2684354560:33280,2952790016:8421376,3221225472:32770,3489660928:8388610,3758096384:0,4026531840:33282,134217728:0,402653184:8421890,671088640:33282,939524096:32768,1207959552:8421888,1476395008:512,1744830464:8421378,2013265920:2,2281701376:8389120,2550136832:33280,2818572288:8421376,3087007744:8389122,3355443200:8388610,3623878656:32770,3892314112:514,4160749568:8388608,1:32768,268435457:2,536870913:8421888,805306369:8388608,1073741825:8421378,1342177281:33280,1610612737:512,1879048193:8389122,2147483649:8421890,2415919105:8421376,2684354561:8388610,2952790017:33282,3221225473:514,3489660929:8389120,3758096385:32770,4026531841:0,134217729:8421890,402653185:8421376,671088641:8388608,939524097:512,1207959553:32768,1476395009:8388610,1744830465:2,2013265921:33282,2281701377:32770,2550136833:8389122,2818572289:514,3087007745:8421888,3355443201:8389120,3623878657:0,3892314113:33280,4160749569:8421378},{0:1074282512,16777216:16384,33554432:524288,50331648:1074266128,67108864:1073741840,83886080:1074282496,100663296:1073758208,117440512:16,134217728:540672,150994944:1073758224,167772160:1073741824,184549376:540688,201326592:524304,218103808:0,234881024:16400,251658240:1074266112,8388608:1073758208,25165824:540688,41943040:16,58720256:1073758224,75497472:1074282512,92274688:1073741824,109051904:524288,125829120:1074266128,142606336:524304,159383552:0,176160768:16384,192937984:1074266112,209715200:1073741840,226492416:540672,243269632:1074282496,260046848:16400,268435456:0,285212672:1074266128,301989888:1073758224,318767104:1074282496,335544320:1074266112,352321536:16,369098752:540688,385875968:16384,402653184:16400,419430400:524288,436207616:524304,452984832:1073741840,469762048:540672,486539264:1073758208,503316480:1073741824,520093696:1074282512,276824064:540688,293601280:524288,310378496:1074266112,327155712:16384,343932928:1073758208,360710144:1074282512,377487360:16,394264576:1073741824,411041792:1074282496,427819008:1073741840,444596224:1073758224,461373440:524304,478150656:0,494927872:16400,511705088:1074266128,528482304:540672},{0:260,1048576:0,2097152:67109120,3145728:65796,4194304:65540,5242880:67108868,6291456:67174660,7340032:67174400,8388608:67108864,9437184:67174656,10485760:65792,11534336:67174404,12582912:67109124,13631488:65536,14680064:4,15728640:256,524288:67174656,1572864:67174404,2621440:0,3670016:67109120,4718592:67108868,5767168:65536,6815744:65540,7864320:260,8912896:4,9961472:256,11010048:67174400,12058624:65796,13107200:65792,14155776:67109124,15204352:67174660,16252928:67108864,16777216:67174656,17825792:65540,18874368:65536,19922944:67109120,20971520:256,22020096:67174660,23068672:67108868,24117248:0,25165824:67109124,26214400:67108864,27262976:4,28311552:65792,29360128:67174400,30408704:260,31457280:65796,32505856:67174404,17301504:67108864,18350080:260,19398656:67174656,20447232:0,21495808:65540,22544384:67109120,23592960:256,24641536:67174404,25690112:65536,26738688:67174660,27787264:65796,28835840:67108868,29884416:67109124,30932992:67174400,31981568:4,33030144:65792},{0:2151682048,65536:2147487808,131072:4198464,196608:2151677952,262144:0,327680:4198400,393216:2147483712,458752:4194368,524288:2147483648,589824:4194304,655360:64,720896:2147487744,786432:2151678016,851968:4160,917504:4096,983040:2151682112,32768:2147487808,98304:64,163840:2151678016,229376:2147487744,294912:4198400,360448:2151682112,425984:0,491520:2151677952,557056:4096,622592:2151682048,688128:4194304,753664:4160,819200:2147483648,884736:4194368,950272:4198464,1015808:2147483712,1048576:4194368,1114112:4198400,1179648:2147483712,1245184:0,1310720:4160,1376256:2151678016,1441792:2151682048,1507328:2147487808,1572864:2151682112,1638400:2147483648,1703936:2151677952,1769472:4198464,1835008:2147487744,1900544:4194304,1966080:64,2031616:4096,1081344:2151677952,1146880:2151682112,1212416:0,1277952:4198400,1343488:4194368,1409024:2147483648,1474560:2147487808,1540096:64,1605632:2147483712,1671168:4096,1736704:2147487744,1802240:2151678016,1867776:4160,1933312:2151682048,1998848:4194304,2064384:4198464},{0:128,4096:17039360,8192:262144,12288:536870912,16384:537133184,20480:16777344,24576:553648256,28672:262272,32768:16777216,36864:537133056,40960:536871040,45056:553910400,49152:553910272,53248:0,57344:17039488,61440:553648128,2048:17039488,6144:553648256,10240:128,14336:17039360,18432:262144,22528:537133184,26624:553910272,30720:536870912,34816:537133056,38912:0,43008:553910400,47104:16777344,51200:536871040,55296:553648128,59392:16777216,63488:262272,65536:262144,69632:128,73728:536870912,77824:553648256,81920:16777344,86016:553910272,90112:537133184,94208:16777216,98304:553910400,102400:553648128,106496:17039360,110592:537133056,114688:262272,118784:536871040,122880:0,126976:17039488,67584:553648256,71680:16777216,75776:17039360,79872:537133184,83968:536870912,88064:17039488,92160:128,96256:553910272,100352:262272,104448:553910400,108544:0,112640:553648128,116736:16777344,120832:262144,124928:537133056,129024:536871040},{0:268435464,256:8192,512:270532608,768:270540808,1024:268443648,1280:2097152,1536:2097160,1792:268435456,2048:0,2304:268443656,2560:2105344,2816:8,3072:270532616,3328:2105352,3584:8200,3840:270540800,128:270532608,384:270540808,640:8,896:2097152,1152:2105352,1408:268435464,1664:268443648,1920:8200,2176:2097160,2432:8192,2688:268443656,2944:270532616,3200:0,3456:270540800,3712:2105344,3968:268435456,4096:268443648,4352:270532616,4608:270540808,4864:8200,5120:2097152,5376:268435456,5632:268435464,5888:2105344,6144:2105352,6400:0,6656:8,6912:270532608,7168:8192,7424:268443656,7680:270540800,7936:2097160,4224:8,4480:2105344,4736:2097152,4992:268435464,5248:268443648,5504:8200,5760:270540808,6016:270532608,6272:270540800,6528:270532616,6784:8192,7040:2105352,7296:2097160,7552:0,7808:268435456,8064:268443656},{0:1048576,16:33555457,32:1024,48:1049601,64:34604033,80:0,96:1,112:34603009,128:33555456,144:1048577,160:33554433,176:34604032,192:34603008,208:1025,224:1049600,240:33554432,8:34603009,24:0,40:33555457,56:34604032,72:1048576,88:33554433,104:33554432,120:1025,136:1049601,152:33555456,168:34603008,184:1048577,200:1024,216:34604033,232:1,248:1049600,256:33554432,272:1048576,288:33555457,304:34603009,320:1048577,336:33555456,352:34604032,368:1049601,384:1025,400:34604033,416:1049600,432:1,448:0,464:34603008,480:33554433,496:1024,264:1049600,280:33555457,296:34603009,312:1,328:33554432,344:1048576,360:1025,376:34604032,392:33554433,408:34603008,424:0,440:34604033,456:1049601,472:1024,488:33555456,504:1048577},{0:134219808,1:131072,2:134217728,3:32,4:131104,5:134350880,6:134350848,7:2048,8:134348800,9:134219776,10:133120,11:134348832,12:2080,13:0,14:134217760,15:133152,2147483648:2048,2147483649:134350880,2147483650:134219808,2147483651:134217728,2147483652:134348800,2147483653:133120,2147483654:133152,2147483655:32,2147483656:134217760,2147483657:2080,2147483658:131104,2147483659:134350848,2147483660:0,2147483661:134348832,2147483662:134219776,2147483663:131072,16:133152,17:134350848,18:32,19:2048,20:134219776,21:134217760,22:134348832,23:131072,24:0,25:131104,26:134348800,27:134219808,28:134350880,29:133120,30:2080,31:134217728,2147483664:131072,2147483665:2048,2147483666:134348832,2147483667:133152,2147483668:32,2147483669:134348800,2147483670:134217728,2147483671:134219808,2147483672:134350880,2147483673:134217760,2147483674:134219776,2147483675:0,2147483676:133120,2147483677:2080,2147483678:131104,2147483679:134350848}],u=[4160749569,528482304,33030144,2064384,129024,8064,504,2147483679],o=i.DES=r.extend({_doReset:function(){for(var t=this._key.words,e=[],r=0;r<56;r++){var i=h[r]-1;e[r]=t[i>>>5]>>>31-i%32&1}for(var n=this._subKeys=[],o=0;o<16;o++){var s=n[o]=[],c=f[o];for(r=0;r<24;r++)s[r/6|0]|=e[(l[r]-1+c)%28]<<31-r%6,s[4+(r/6|0)]|=e[28+(l[r+24]-1+c)%28]<<31-r%6;s[0]=s[0]<<1|s[0]>>>31;for(r=1;r<7;r++)s[r]=s[r]>>>4*(r-1)+3;s[7]=s[7]<<5|s[7]>>>27}var a=this._invSubKeys=[];for(r=0;r<16;r++)a[r]=n[15-r]},encryptBlock:function(t,e){this._doCryptBlock(t,e,this._subKeys)},decryptBlock:function(t,e){this._doCryptBlock(t,e,this._invSubKeys)},_doCryptBlock:function(t,e,r){this._lBlock=t[e],this._rBlock=t[e+1],p.call(this,4,252645135),p.call(this,16,65535),_.call(this,2,858993459),_.call(this,8,16711935),p.call(this,1,1431655765);for(var i=0;i<16;i++){for(var n=r[i],o=this._lBlock,s=this._rBlock,c=0,a=0;a<8;a++)c|=d[a][((s^n[a])&u[a])>>>0];this._lBlock=s,this._rBlock=o^c}var h=this._lBlock;this._lBlock=this._rBlock,this._rBlock=h,p.call(this,1,1431655765),_.call(this,8,16711935),_.call(this,2,858993459),p.call(this,16,65535),p.call(this,4,252645135),t[e]=this._lBlock,t[e+1]=this._rBlock},keySize:2,ivSize:2,blockSize:2});function p(t,e){var r=(this._lBlock>>>t^this._rBlock)&e;this._rBlock^=r,this._lBlock^=r<<t}function _(t,e){var r=(this._rBlock>>>t^this._lBlock)&e;this._lBlock^=r,this._rBlock^=r<<t}t.DES=r._createHelper(o);var s=i.TripleDES=r.extend({_doReset:function(){var t=this._key.words;if(2!==t.length&&4!==t.length&&t.length<6)throw new Error("Invalid key length - 3DES requires the key length to be 64, 128, 192 or >192.");var e=t.slice(0,2),r=t.length<4?t.slice(0,2):t.slice(2,4),i=t.length<6?t.slice(0,2):t.slice(4,6);this._des1=o.createEncryptor(n.create(e)),this._des2=o.createEncryptor(n.create(r)),this._des3=o.createEncryptor(n.create(i))},encryptBlock:function(t,e){this._des1.encryptBlock(t,e),this._des2.decryptBlock(t,e),this._des3.encryptBlock(t,e)},decryptBlock:function(t,e){this._des3.decryptBlock(t,e),this._des2.encryptBlock(t,e),this._des1.decryptBlock(t,e)},keySize:6,ivSize:2,blockSize:2});t.TripleDES=r._createHelper(s)}(),function(){var t=bt,e=t.lib.StreamCipher,r=t.algo,i=r.RC4=e.extend({_doReset:function(){for(var t=this._key,e=t.words,r=t.sigBytes,i=this._S=[],n=0;n<256;n++)i[n]=n;n=0;for(var o=0;n<256;n++){var s=n%r,c=e[s>>>2]>>>24-s%4*8&255;o=(o+i[n]+c)%256;var a=i[n];i[n]=i[o],i[o]=a}this._i=this._j=0},_doProcessBlock:function(t,e){t[e]^=n.call(this)},keySize:8,ivSize:0});function n(){for(var t=this._S,e=this._i,r=this._j,i=0,n=0;n<4;n++){r=(r+t[e=(e+1)%256])%256;var o=t[e];t[e]=t[r],t[r]=o,i|=t[(t[e]+t[r])%256]<<24-8*n}return this._i=e,this._j=r,i}t.RC4=e._createHelper(i);var o=r.RC4Drop=i.extend({cfg:i.cfg.extend({drop:192}),_doReset:function(){i._doReset.call(this);for(var t=this.cfg.drop;0<t;t--)n.call(this)}});t.RC4Drop=e._createHelper(o)}(),bt.mode.CTRGladman=(ot=bt.lib.BlockCipherMode.extend(),st=ot.Encryptor=ot.extend({processBlock:function(t,e){var r,i=this._cipher,n=i.blockSize,o=this._iv,s=this._counter;o&&(s=this._counter=o.slice(0),this._iv=void 0),0===((r=s)[0]=Et(r[0]))&&(r[1]=Et(r[1]));var c=s.slice(0);i.encryptBlock(c,0);for(var a=0;a<n;a++)t[e+a]^=c[a]}}),ot.Decryptor=st,ot),at=(ct=bt).lib.StreamCipher,ht=ct.algo,lt=[],ft=[],dt=[],ut=ht.Rabbit=at.extend({_doReset:function(){for(var t=this._key.words,e=this.cfg.iv,r=0;r<4;r++)t[r]=16711935&(t[r]<<8|t[r]>>>24)|4278255360&(t[r]<<24|t[r]>>>8);var i=this._X=[t[0],t[3]<<16|t[2]>>>16,t[1],t[0]<<16|t[3]>>>16,t[2],t[1]<<16|t[0]>>>16,t[3],t[2]<<16|t[1]>>>16],n=this._C=[t[2]<<16|t[2]>>>16,4294901760&t[0]|65535&t[1],t[3]<<16|t[3]>>>16,4294901760&t[1]|65535&t[2],t[0]<<16|t[0]>>>16,4294901760&t[2]|65535&t[3],t[1]<<16|t[1]>>>16,4294901760&t[3]|65535&t[0]];for(r=this._b=0;r<4;r++)Rt.call(this);for(r=0;r<8;r++)n[r]^=i[r+4&7];if(e){var o=e.words,s=o[0],c=o[1],a=16711935&(s<<8|s>>>24)|4278255360&(s<<24|s>>>8),h=16711935&(c<<8|c>>>24)|4278255360&(c<<24|c>>>8),l=a>>>16|4294901760&h,f=h<<16|65535&a;n[0]^=a,n[1]^=l,n[2]^=h,n[3]^=f,n[4]^=a,n[5]^=l,n[6]^=h,n[7]^=f;for(r=0;r<4;r++)Rt.call(this)}},_doProcessBlock:function(t,e){var r=this._X;Rt.call(this),lt[0]=r[0]^r[5]>>>16^r[3]<<16,lt[1]=r[2]^r[7]>>>16^r[5]<<16,lt[2]=r[4]^r[1]>>>16^r[7]<<16,lt[3]=r[6]^r[3]>>>16^r[1]<<16;for(var i=0;i<4;i++)lt[i]=16711935&(lt[i]<<8|lt[i]>>>24)|4278255360&(lt[i]<<24|lt[i]>>>8),t[e+i]^=lt[i]},blockSize:4,ivSize:2}),ct.Rabbit=at._createHelper(ut),bt.mode.CTR=(pt=bt.lib.BlockCipherMode.extend(),_t=pt.Encryptor=pt.extend({processBlock:function(t,e){var r=this._cipher,i=r.blockSize,n=this._iv,o=this._counter;n&&(o=this._counter=n.slice(0),this._iv=void 0);var s=o.slice(0);r.encryptBlock(s,0),o[i-1]=o[i-1]+1|0;for(var c=0;c<i;c++)t[e+c]^=s[c]}}),pt.Decryptor=_t,pt),yt=(vt=bt).lib.StreamCipher,gt=vt.algo,Bt=[],wt=[],kt=[],St=gt.RabbitLegacy=yt.extend({_doReset:function(){for(var t=this._key.words,e=this.cfg.iv,r=this._X=[t[0],t[3]<<16|t[2]>>>16,t[1],t[0]<<16|t[3]>>>16,t[2],t[1]<<16|t[0]>>>16,t[3],t[2]<<16|t[1]>>>16],i=this._C=[t[2]<<16|t[2]>>>16,4294901760&t[0]|65535&t[1],t[3]<<16|t[3]>>>16,4294901760&t[1]|65535&t[2],t[0]<<16|t[0]>>>16,4294901760&t[2]|65535&t[3],t[1]<<16|t[1]>>>16,4294901760&t[3]|65535&t[0]],n=this._b=0;n<4;n++)Mt.call(this);for(n=0;n<8;n++)i[n]^=r[n+4&7];if(e){var o=e.words,s=o[0],c=o[1],a=16711935&(s<<8|s>>>24)|4278255360&(s<<24|s>>>8),h=16711935&(c<<8|c>>>24)|4278255360&(c<<24|c>>>8),l=a>>>16|4294901760&h,f=h<<16|65535&a;i[0]^=a,i[1]^=l,i[2]^=h,i[3]^=f,i[4]^=a,i[5]^=l,i[6]^=h,i[7]^=f;for(n=0;n<4;n++)Mt.call(this)}},_doProcessBlock:function(t,e){var r=this._X;Mt.call(this),Bt[0]=r[0]^r[5]>>>16^r[3]<<16,Bt[1]=r[2]^r[7]>>>16^r[5]<<16,Bt[2]=r[4]^r[1]>>>16^r[7]<<16,Bt[3]=r[6]^r[3]>>>16^r[1]<<16;for(var i=0;i<4;i++)Bt[i]=16711935&(Bt[i]<<8|Bt[i]>>>24)|4278255360&(Bt[i]<<24|Bt[i]>>>8),t[e+i]^=Bt[i]},blockSize:4,ivSize:2}),vt.RabbitLegacy=yt._createHelper(St),bt.pad.ZeroPadding={pad:function(t,e){var r=4*e;t.clamp(),t.sigBytes+=r-(t.sigBytes%r||r)},unpad:function(t){var e=t.words,r=t.sigBytes-1;for(r=t.sigBytes-1;0<=r;r--)if(e[r>>>2]>>>24-r%4*8&255){t.sigBytes=r+1;break}}},bt});
var WETV_BASE = "https://wetv.vip";
var WETV_LANG_PATH = "/vi";
var WETV_API_BASE = WETV_BASE + "/api";
var WETV_PLAY_BASE = "https://play.wetv.vip";
var WETV_FILTER_API = "https://pbaccess.wetv.vip/trpc.video_app_international.trpc_filter_page.FilterPage/GetFilterPage";
var WETV_NEXT_BUILD = "wetv_prod_4900";
var WETV_NEXT_BUILD_KEY = "wetv.next.build.v1";
var WETV_NEXT_BUILD_TTL_MS = 6 * 60 * 60 * 1000;
var WETV_COUNTRY_CODE = "153569";
var WETV_LANG_CODE = "1491994";
var WETV_LANG = "vi";
var WETV_VIDEO_APPID = "1200004";
var WETV_PLATFORM = "4830201";
var WETV_SDTFROM = "1002";
var WETV_APP_VER = "2.8.44";
var WETV_GUID_KEY = "wetv.guid.v1";
var WETV_COOKIE_STORE_KEY = "wetv.cookie.store.v1";
var WETV_COOKIE_TTL_MS = 12 * 60 * 60 * 1000;
var WETV_PAGE_CTX_PREFIX = "wetv.pagectx.v1:";
var WETV_FILTER_CTX_PREFIX = "wetv.filterctx.v1:";
var WETV_SUGGEST_CACHE_PREFIX = "wetv.suggest.v1:";

var WETV_QUALITY_LABELS = {
    ld: "144P",
    sd: "360P",
    hd: "480P",
    shd: "720P",
    fhd: "1080P",
    uhd: "4K",
    hdr10: "HDR",
    dolby: "Dolby"
};

function trimText(value) {
    if (value == null) return "";
    return String(value).replace(/\s+/g, " ").replace(/^\s+|\s+$/g, "");
}

function isArray(value) {
    return Object.prototype.toString.call(value) === "[object Array]";
}

function safeJsonParse(text) {
    try {
        return JSON.parse(String(text || ""));
    } catch (e) {
        return null;
    }
}

function decodeURIComponentSafe(value) {
    try {
        return decodeURIComponent(String(value || "").replace(/\+/g, " "));
    } catch (e) {
        return String(value || "");
    }
}

function htmlEscape(text) {
    return String(text == null ? "" : text)
        .replace(/&/g, "&amp;")
        .replace(/</g, "&lt;")
        .replace(/>/g, "&gt;")
        .replace(/"/g, "&quot;")
        .replace(/'/g, "&#39;");
}

function htmlDescription(text) {
    text = trimText(text);
    return text ? "<p>" + htmlEscape(text) + "</p>" : "";
}

function joinParts(parts, sep) {
    var out = [];
    for (var i = 0; i < parts.length; i++) {
        var value = trimText(parts[i]);
        if (value) out.push(value);
    }
    return out.join(sep || " · ");
}

function firstValue(obj, keys) {
    obj = obj || {};
    for (var i = 0; i < keys.length; i++) {
        var value = obj[keys[i]];
        if (value != null && value !== "") return value;
    }
    return "";
}

function buildQuery(params, keepEmpty) {
    var parts = [];
    for (var key in params) {
        if (!params.hasOwnProperty(key)) continue;
        if (params[key] == null) continue;
        if (!keepEmpty && params[key] === "") continue;
        parts.push(encodeURIComponent(key) + "=" + encodeURIComponent(String(params[key])));
    }
    return parts.join("&");
}

function appendQuery(url, params, keepEmpty) {
    var query = buildQuery(params || {}, keepEmpty);
    if (!query) return url;
    return url + (url.indexOf("?") >= 0 ? "&" : "?") + query;
}

function getUrlOrigin(url) {
    var match = String(url || "").match(/^(https?:\/\/[^\/?#]+)/i);
    return match && match[1] ? match[1] : "";
}

function getUrlHost(url) {
    var match = String(url || "").match(/^https?:\/\/([^\/?#]+)/i);
    return match && match[1] ? String(match[1]).toLowerCase() : "";
}

function normalizeUrl(url) {
    url = trimText(url).replace(/&amp;/g, "&");
    if (!url) return "";
    if (url.indexOf("wetv:") === 0 || url.indexOf("tenvideoi18n://") === 0) return url;
    if (url.indexOf("//") === 0) return "https:" + url;
    if (url.indexOf("/") === 0) return WETV_BASE + url;
    if (!/^[a-zA-Z]+:\/\//.test(url)) return WETV_BASE + "/" + url.replace(/^\/+/, "");
    return url;
}

function normalizeImage(url) {
    url = normalizeUrl(url);
    return url ? url.replace(/^http:\/\//i, "https://") : "";
}

function getQueryParam(url, key) {
    var re = new RegExp("[?&]" + String(key || "").replace(/[.*+?^${}()|[\]\\]/g, "\\$&") + "=([^&#]*)", "i");
    var match = String(url || "").match(re);
    return match && match[1] ? decodeURIComponentSafe(match[1]) : "";
}

function getStoredValue(key) {
    try {
        if (typeof localStorage !== "undefined" && localStorage && localStorage.getItem) return localStorage.getItem(key) || "";
    } catch (e) {}
    return "";
}

function setStoredValue(key, value) {
    try {
        if (typeof localStorage !== "undefined" && localStorage && localStorage.setItem) {
            localStorage.setItem(key, value);
            return true;
        }
    } catch (e) {}
    return false;
}

function resolveWetvNextBuild(forceRefresh) {
    var now = Date.now ? Date.now() : new Date().getTime();
    if (!forceRefresh) {
        var cached = safeJsonParse(getStoredValue(WETV_NEXT_BUILD_KEY));
        if (cached && /^wetv_prod_\d+$/.test(trimText(cached.build))
                && now - Number(cached.savedAt || 0) < WETV_NEXT_BUILD_TTL_MS) {
            WETV_NEXT_BUILD = trimText(cached.build);
            return WETV_NEXT_BUILD;
        }
    }

    try {
        var result = fetchText(WETV_BASE + "/", {
            headers: { Referer: WETV_BASE + WETV_LANG_PATH }
        });
        var html = String(result.text || "");
        var match = html.match(/"buildId"\s*:\s*"(wetv_prod_\d+)"/i);
        if (!match) match = html.match(/\b(wetv_prod_\d+)\b/i);
        if (match && match[1]) {
            WETV_NEXT_BUILD = match[1];
            setStoredValue(WETV_NEXT_BUILD_KEY, JSON.stringify({
                build: WETV_NEXT_BUILD,
                savedAt: now
            }));
        }
    } catch (e) {}
    return WETV_NEXT_BUILD;
}

function fetchWetvNextJson(path, query, referer) {
    path = String(path || "").replace(/^\/+/, "");
    query = String(query || "").replace(/^\?/, "");
    var build = resolveWetvNextBuild(false);
    var url = WETV_BASE + "/_next/data/" + build + "/" + path + (query ? "?" + query : "");
    try {
        return fetchJson(url, { headers: { Referer: referer || (WETV_BASE + WETV_LANG_PATH) } });
    } catch (firstError) {
        var refreshed = resolveWetvNextBuild(true);
        if (refreshed === build) throw firstError;
        url = WETV_BASE + "/_next/data/" + refreshed + "/" + path + (query ? "?" + query : "");
        return fetchJson(url, { headers: { Referer: referer || (WETV_BASE + WETV_LANG_PATH) } });
    }
}

function getSessionCacheValue(key) {
    try {
        if (typeof cacheStorage !== "undefined" && cacheStorage && cacheStorage.getItem) return cacheStorage.getItem(key) || "";
    } catch (e) {}
    return "";
}

function setSessionCacheValue(key, value) {
    try {
        if (typeof cacheStorage !== "undefined" && cacheStorage && cacheStorage.setItem) {
            cacheStorage.setItem(key, value);
            return true;
        }
    } catch (e) {}
    return false;
}

function removeSessionCacheValue(key) {
    try {
        if (typeof cacheStorage !== "undefined" && cacheStorage) {
            if (typeof cacheStorage.removeItem === "function") {
                cacheStorage.removeItem(key);
                return true;
            }
            if (typeof cacheStorage.deleteItem === "function") {
                cacheStorage.deleteItem(key);
                return true;
            }
            if (typeof cacheStorage["delete"] === "function") {
                cacheStorage["delete"](key);
                return true;
            }
            if (typeof cacheStorage.setItem === "function") {
                cacheStorage.setItem(key, "");
                return true;
            }
        }
    } catch (e) {}
    return false;
}

function randomHex(length) {
    var out = "";
    for (var i = 0; i < length; i++) out += Math.floor(Math.random() * 16).toString(16);
    return out;
}

function getWetvGuid() {
    var guid = trimText(getStoredValue(WETV_GUID_KEY));
    if (!/^[0-9a-f]{16,32}$/i.test(guid)) {
        guid = randomHex(32);
        setStoredValue(WETV_GUID_KEY, guid);
    }
    return guid;
}

function readCookieStore() {
    var parsed = safeJsonParse(getStoredValue(WETV_COOKIE_STORE_KEY));
    return parsed && typeof parsed === "object" ? parsed : {};
}

function writeCookieStore(store) {
    setStoredValue(WETV_COOKIE_STORE_KEY, JSON.stringify(store || {}));
}

function readRuntimeCookie(url) {
    var cookie = "";
    var urls = [url, WETV_BASE, WETV_BASE + "/vi/", WETV_PLAY_BASE];
    try {
        if (typeof getCookie === "function") {
            for (var i = 0; i < urls.length; i++) {
                if (urls[i]) cookie = mergeCookieHeaders(cookie, getCookie(urls[i]));
            }
        }
    } catch (e0) {}
    try {
        if (typeof localCookie !== "undefined" && localCookie && typeof localCookie.getCookie === "function") {
            cookie = mergeCookieHeaders(cookie, localCookie.getCookie(url));
        }
    } catch (e) {}
    try {
        if (typeof document !== "undefined" && document && document.cookie) {
            cookie = mergeCookieHeaders(cookie, document.cookie);
        }
    } catch (e2) {}
    return normalizeCookieHeader(cookie);
}

function readStoredCookieForUrl(url) {
    var origin = getUrlOrigin(url);
    if (!origin) return "";
    var store = readCookieStore();
    var item = store[origin] || {};
    var cookie = normalizeCookieHeader(item.cookie || "");
    var savedAt = Number(item.savedAt || 0);
    if (cookie && savedAt && new Date().getTime() - savedAt <= WETV_COOKIE_TTL_MS) return cookie;
    if (store[origin]) {
        delete store[origin];
        writeCookieStore(store);
    }
    return "";
}

function saveCookieForUrl(url, setCookieText) {
    var origin = getUrlOrigin(url);
    if (!origin) return "";
    var incoming = normalizeSetCookieHeader(setCookieText);
    if (!incoming) return "";
    var merged = mergeCookieHeaders(readStoredCookieForUrl(url), incoming);
    if (!merged) return "";
    var store = readCookieStore();
    store[origin] = { cookie: merged, savedAt: new Date().getTime() };
    writeCookieStore(store);
    return merged;
}

function buildPublicCookieHeader() {
    var guid = getWetvGuid();
    return normalizeCookieHeader([
        "guid=" + guid,
        "video_guid=" + guid,
        "uin=" + guid,
        "wetv_pt=v",
        "vplatform=2",
        "country_code=" + WETV_COUNTRY_CODE,
        "lang_code=" + WETV_LANG_CODE,
        "wetv_lang=" + WETV_LANG,
        "video_appid=" + WETV_VIDEO_APPID
    ].join("; "));
}

function buildWetvCookieHeader(url) {
    return mergeCookieHeaders(
        buildPublicCookieHeader(),
        mergeCookieHeaders(readStoredCookieForUrl(url), readRuntimeCookie(url))
    );
}

function buildRuntimeCookieHeader(url) {
    return mergeCookieHeaders(readStoredCookieForUrl(url), readRuntimeCookie(url));
}

function buildMediaCookieHeader(url) {
    var host = getUrlHost(url);
    if (/(\.|^)wetv\.vip$/i.test(host)) return buildRuntimeCookieHeader(url);
    return readStoredCookieForUrl(url);
}

function buildAllWetvCookieHeader(primaryUrl) {
    return mergeCookieHeaders(
        mergeCookieHeaders(buildWetvCookieHeader(WETV_BASE), buildWetvCookieHeader(WETV_PLAY_BASE)),
        primaryUrl ? buildWetvCookieHeader(primaryUrl) : ""
    );
}

function mergeCookieHeaders(left, right) {
    var jar = {};
    addCookieHeaderToJar(jar, left);
    addCookieHeaderToJar(jar, right);
    var out = [];
    for (var key in jar) {
        if (jar.hasOwnProperty(key) && key) out.push(key + "=" + jar[key]);
    }
    return out.join("; ");
}

function addCookieHeaderToJar(jar, text) {
    text = normalizeCookieHeader(text);
    if (!text) return;
    var parts = text.split(";");
    for (var i = 0; i < parts.length; i++) {
        var pair = trimText(parts[i]);
        var eq = pair.indexOf("=");
        if (eq <= 0) continue;
        var name = trimText(pair.slice(0, eq));
        var value = trimText(pair.slice(eq + 1));
        if (isCookieAttribute(name)) continue;
        jar[name] = value;
    }
}

function normalizeCookieHeader(text) {
    text = String(text == null ? "" : text).replace(/[\r\n]+/g, "; ");
    text = text.replace(/,\s*(?=[A-Za-z0-9_.-]+=)/g, "; ");
    var jar = {};
    var parts = text.split(";");
    for (var i = 0; i < parts.length; i++) {
        var pair = trimText(parts[i]);
        var eq = pair.indexOf("=");
        if (eq <= 0) continue;
        var name = trimText(pair.slice(0, eq));
        var value = trimText(pair.slice(eq + 1));
        if (!name || isCookieAttribute(name)) continue;
        jar[name] = value;
    }
    var out = [];
    for (var key in jar) if (jar.hasOwnProperty(key) && key) out.push(key + "=" + jar[key]);
    return out.join("; ");
}

function normalizeSetCookieHeader(text) {
    text = String(text == null ? "" : text);
    if (!text) return "";
    var chunks = text.replace(/\r/g, "\n").split(/\n|,(?=\s*[A-Za-z0-9_.-]+=)/);
    var out = [];
    for (var i = 0; i < chunks.length; i++) {
        var first = trimText(String(chunks[i] || "").split(";")[0]);
        var eq = first.indexOf("=");
        if (eq <= 0) continue;
        var name = trimText(first.slice(0, eq));
        if (!name || isCookieAttribute(name)) continue;
        out.push(name + "=" + trimText(first.slice(eq + 1)));
    }
    return normalizeCookieHeader(out.join("; "));
}

function isCookieAttribute(name) {
    name = String(name || "").toLowerCase();
    return name === "path" || name === "domain" || name === "expires" || name === "max-age" ||
        name === "secure" || name === "httponly" || name === "samesite" || name === "priority";
}

function getCookieValue(cookie, name) {
    var parts = normalizeCookieHeader(cookie).split(";");
    for (var i = 0; i < parts.length; i++) {
        var pair = trimText(parts[i]);
        var eq = pair.indexOf("=");
        if (eq <= 0) continue;
        if (trimText(pair.slice(0, eq)) === name) return trimText(pair.slice(eq + 1));
    }
    return "";
}

function collectResponseHeaders(headers) {
    var out = {};
    if (!headers) return out;
    try {
        if (typeof headers.forEach === "function") {
            headers.forEach(function (value, key) {
                out[String(key || "").toLowerCase()] = String(value || "");
            });
        }
    } catch (e) {}
    var keys = ["set-cookie", "Set-Cookie", "content-type", "location", "Location"];
    for (var i = 0; i < keys.length; i++) {
        var value = getHeaderValue(headers, keys[i]);
        if (value) out[String(keys[i]).toLowerCase()] = value;
    }
    return out;
}

function getHeaderValue(headers, name) {
    if (!headers) return "";
    var names = [name, String(name || "").toLowerCase(), headerTitleCase(name)];
    for (var i = 0; i < names.length; i++) {
        try {
            if (typeof headers.get === "function") {
                var direct = headers.get(names[i]);
                if (direct) return String(direct);
            } else if (headers[names[i]]) {
                return String(headers[names[i]]);
            }
        } catch (e) {}
    }
    return "";
}

function headerTitleCase(name) {
    return String(name || "").replace(/(^|-)([a-z])/g, function (_, a, b) {
        return a + String(b || "").toUpperCase();
    });
}

function getDefaultHeaders(extra, url) {
    url = normalizeUrl(url || WETV_BASE);
    var headers = {
        Accept: "application/json,text/plain,text/html,*/*",
        "Accept-Language": "vi,en;q=0.9,en-US;q=0.8,zh-CN;q=0.7,zh;q=0.6",
        Referer: WETV_BASE + WETV_LANG_PATH
    };
    var cookie = buildWetvCookieHeader(url);
    if (cookie) headers.Cookie = cookie;
    extra = extra || {};
    for (var key in extra) {
        if (extra.hasOwnProperty(key) && extra[key] != null) headers[key] = extra[key];
    }
    return headers;
}

function getWetvUserAgent() {
    var userAgent = appWetvUserAgent("system");
    if (userAgent) return userAgent;
    userAgent = appWetvUserAgent("chrome");
    if (userAgent) return userAgent;
    userAgent = appWetvUserAgent("android");
    if (userAgent) return userAgent;
    try {
        if (typeof navigator !== "undefined" && navigator && navigator.userAgent) return String(navigator.userAgent || "");
    } catch (e) {}
    return "";
}

function appWetvUserAgent(kind) {
    try {
        if (typeof UserAgent !== "undefined" && UserAgent && typeof UserAgent[kind] === "function") {
            var userAgent = String(UserAgent[kind]() || "");
            if (userAgent) return userAgent;
        }
    } catch (e) {}
    try {
        if (typeof userAgents === "function") {
            var value = kind ? userAgents(kind) : userAgents();
            value = String(value || "");
            if (value) return value;
        }
    } catch (e2) {}
    return "";
}

function fetchText(url, options) {
    url = normalizeUrl(url);
    options = options || {};
    var rawHeaders = !!options.rawHeaders;
    delete options.rawHeaders;
    options.headers = rawHeaders ? (options.headers || {}) : getDefaultHeaders(options.headers || {}, url);
    var response = null, text = "", result = null;
    if (typeof httpRequest === "function") {
        try {
            response = httpRequest(url, { method: options.method || "GET", headers: options.headers, body: options.body, timeout: options.timeout || 7000 });
            text = String(response && response.body || "");
            result = { url: String(response && (response.url || response.finalUrl) || url), status: Number(response && response.status || 0), ok: !!(response && (response.isSuccessful || response.ok)), text: text, headers: collectResponseHeaders(response && response.headers), response: response };
        } catch (e0) {}
    }
    if (!result && typeof fetch === "function") {
        response = fetch(url, options);
        try { text = String(response.text() || ""); } catch (e) {}
        result = { url: response && response.url ? String(response.url || url) : String(url || ""), status: response && typeof response.status !== "undefined" ? response.status : 0, ok: !!(response && response.ok), text: text, headers: collectResponseHeaders(response && response.headers), response: response };
    }
    if (!result) result = { url: url, status: 0, ok: false, text: "", headers: {}, response: null };
    var setCookie = result.headers["set-cookie"] || "";
    if (setCookie) saveCookieForUrl(result.url || url, setCookie);
    return result;
}

function fetchJson(url, options) {
    var result = fetchText(url, options || {});
    var text = trimText(result.text);
    var json = safeJsonParse(unwrapJsonp(text));
    if (!json && text.indexOf("{") >= 0) json = safeJsonParse(text.substring(text.indexOf("{"), text.lastIndexOf("}") + 1));
    if (!json) throw new Error("WeTV không trả JSON: HTTP " + result.status);
    return json;
}

function unwrapJsonp(text) {
    text = trimText(text);
    var first = text.indexOf("(");
    var last = text.lastIndexOf(")");
    if (first > 0 && last > first && /^[\w$.]+$/.test(text.slice(0, first))) return text.slice(first + 1, last);
    return text;
}

function postJson(url, body, referer) {
    return fetchJson(url, {
        method: "POST",
        body: JSON.stringify(body || {}),
        headers: {
            "Content-Type": "application/json",
            Origin: WETV_BASE,
            Referer: referer || (WETV_BASE + WETV_LANG_PATH)
        }
    });
}

function commonHomeList() {
    return [
        { title: "Đề xuất", input: buildListInput("channel", { id: "1001", title: "Đề xuất", home: true }), script: "gen.js" },
        { title: "Phim truyền hình", input: buildListInput("channel", { id: "10274", title: "Phim truyền hình" }), script: "gen.js" },
        { title: "Phim điện ảnh", input: buildListInput("channel", { id: "10276", title: "Phim điện ảnh" }), script: "gen.js" },
        { title: "Anime", input: buildListInput("channel", { id: "10277", title: "Anime" }), script: "gen.js" },
        { title: "Miễn phí", input: buildListInput("channel", { id: "10373", title: "Miễn phí" }), script: "gen.js" },
        { title: "Tất cả hot", input: buildListInput("filter", { title: "Tất cả hot", choice: defaultFilterChoice({ first_category: "0", sort: "2" }) }), script: "gen.js" },
        { title: "Mới nhất", input: buildListInput("filter", { title: "Mới nhất", choice: defaultFilterChoice({ first_category: "0", sort: "1" }) }), script: "gen.js" },
        { title: "Đánh giá cao", input: buildListInput("filter", { title: "Đánh giá cao", choice: defaultFilterChoice({ first_category: "0", sort: "4" }) }), script: "gen.js" }
    ];
}

function commonGenreList() {
    var out = [
        { title: "Đề xuất", input: buildListInput("channel", { id: "1001", title: "Đề xuất", home: true }), script: "gen.js" },
        { title: "Phim truyền hình", input: buildListInput("filter", { title: "Phim truyền hình", choice: defaultFilterChoice({ first_category: "2" }) }), script: "gen.js" },
        { title: "Phim điện ảnh", input: buildListInput("filter", { title: "Phim điện ảnh", choice: defaultFilterChoice({ first_category: "1" }) }), script: "gen.js" },
        { title: "Anime", input: buildListInput("filter", { title: "Anime", choice: defaultFilterChoice({ first_category: "3" }) }), script: "gen.js" }
    ];
    try {
        var json = fetchFilteredRaw(defaultFilterChoice({ first_category: "0" }), "");
        var data = getFilterData(json);
        var dims = data.filter && isArray(data.filter.dimensions) ? data.filter.dimensions : [];
        appendFilterDimensionLinks(out, dims);
    } catch (e) {
        appendStaticGenreFallback(out);
    }
    return dedupeMenu(out);
}

function appendFilterDimensionLinks(out, dims) {
    var labels = {
        sort: "Sắp xếp",
        first_category: "Danh mục",
        category_value: "Nhóm",
        "main_genre_id,sub_genre_id": "Thể loại",
        year: "Năm",
        pay_status: "Gói",
        area_id: "Khu vực"
    };
    for (var i = 0; i < dims.length; i++) {
        var dim = dims[i] || {};
        var key = trimText(dim.key || "");
        if (!key || !isArray(dim.options)) continue;
        var label = labels[key] || trimText(dim.name || key);
        for (var j = 0; j < dim.options.length; j++) {
            var opt = dim.options[j] || {};
            var value = trimText(opt.value || "");
            var name = trimText(opt.name || "");
            if (!name || !value || value === "0") continue;
            var choice = defaultFilterChoice({});
            choice[key] = value;
            if (key !== "sort") choice.sort = "2";
            out.push({
                title: label ? (label + ": " + name) : name,
                input: buildListInput("filter", { title: name, choice: choice }),
                script: "gen.js"
            });
        }
    }
}

function appendStaticGenreFallback(out) {
    var genres = ["Lãng mạn", "Cổ trang", "Hành động", "Kinh dị", "Hài", "BL", "Thái Lan", "Trung Quốc", "Hàn Quốc"];
    for (var i = 0; i < genres.length; i++) {
        out.push({ title: genres[i], input: genres[i], script: "search.js" });
    }
}

function dedupeMenu(list) {
    var out = [];
    var seen = {};
    for (var i = 0; i < list.length; i++) {
        var item = list[i] || {};
        var key = item.title + "|" + item.input;
        if (!item.title || seen[key]) continue;
        seen[key] = true;
        out.push(item);
    }
    return out;
}

function buildListInput(mode, params) {
    params = params || {};
    params.mode = mode;
    return "wetv:list:" + encodeURIComponent(JSON.stringify(params));
}

function parseListInput(input) {
    input = trimText(input);
    if (input.indexOf("wetv:list:") === 0) return safeJsonParse(decodeURIComponentSafe(input.slice("wetv:list:".length))) || {};
    var json = safeJsonParse(input);
    if (json) return json;
    return { mode: "channel", id: input || "1001", title: input || "Đề xuất" };
}

function buildTrackPayload(payload) {
    return "wetv:track:" + encodeURIComponent(JSON.stringify(payload || {}));
}

function parseTrackPayload(input) {
    input = trimText(input);
    if (input.indexOf("wetv:track:") === 0) return safeJsonParse(decodeURIComponentSafe(input.slice("wetv:track:".length))) || {};
    var json = safeJsonParse(input);
    if (json) return json;
    var ids = parseWetvInput(input);
    ids.url = input;
    return ids;
}

function defaultFilterChoice(extra) {
    var choice = {
        first_category: "0",
        sort: "2",
        "main_genre_id,sub_genre_id": "0",
        category_value: "0",
        year: "0",
        pay_status: "0",
        area_id: "0"
    };
    extra = extra || {};
    for (var key in extra) if (extra.hasOwnProperty(key)) choice[key] = extra[key];
    return choice;
}

function fetchWetvList(input, page) {
    var params = parseListInput(input);
    if (params.mode === "suggest") return {
        items: dedupeCards(isArray(params.cards) ? params.cards : []),
        next: null
    };
    if (params.mode === "suggest_cache") {
        var text = params.key ? getSessionCacheValue(params.key) : "";
        if (params.key) removeSessionCacheValue(params.key);
        var cards = safeJsonParse(text);
        if (!isArray(cards) && isArray(params.cards)) cards = params.cards;
        return {
            items: dedupeCards(isArray(cards) ? cards : []),
            next: null
        };
    }
    if (params.mode === "filter") return fetchFilterList(params, page);
    return fetchChannelList(params, page);
}

function fetchChannelList(params, page) {
    params = params || {};
    var id = trimText(params.id || (params.home ? "1001" : "1001"));
    page = Math.max(1, Number(page || 1));
    var data = fetchChannelPageData(id, page);
    var cards = buildCardsFromModules(data.modules || []);
    return {
        items: dedupeCards(cards),
        next: data.has_next_page && data.page_ctx ? String(page + 1) : null
    };
}

function fetchChannelPageData(id, page) {
    var key = "channel:" + id;
    var data = null;
    var ctx = "";
    for (var current = 1; current <= page; current++) {
        if (current === 1) {
            data = fetchInitialChannelData(id);
        } else {
            ctx = getCachedPageCtx(key, current);
            if (!ctx && data && data.page_ctx) ctx = data.page_ctx;
            if (!ctx) {
                data = fetchInitialChannelData(id);
                ctx = data.page_ctx || "";
            }
            data = fetchApiChannelPage(id, ctx);
        }
        if (data && data.page_ctx) setCachedPageCtx(key, current + 1, data.page_ctx);
    }
    return data || { modules: [], has_next_page: false, page_ctx: "" };
}

function fetchInitialChannelData(id) {
    var path;
    var query = "";
    if (String(id) === "1001") {
        path = "index.json";
    } else {
        path = "channel/" + encodeURIComponent(id) + ".json";
        query = "id=" + encodeURIComponent(id) + "&type=PAGE_TYPE_MODULE_LIST";
    }
    var json = fetchWetvNextJson(path, query, WETV_BASE + WETV_LANG_PATH);
    var data = json && json.pageProps ? json.pageProps.data : null;
    if (!data) throw new Error("Không đọc được danh sách WeTV");
    return data;
}

function fetchApiChannelPage(id, pageCtx) {
    var json = fetchJson(appendQuery(WETV_API_BASE + "/channel", { pageCtx: pageCtx || "", id: id || "1001" }, true), {
        headers: { Referer: WETV_BASE + WETV_LANG_PATH + "/channel/" + encodeURIComponent(id || "1001") }
    });
    if (json.retCode != null && Number(json.retCode) !== 0) throw new Error("WeTV lỗi danh sách: " + (json.error && json.error.message || json.retCode));
    return json.response || { modules: [], has_next_page: false, page_ctx: "" };
}

function getCachedPageCtx(key, page) {
    return getSessionCacheValue(WETV_PAGE_CTX_PREFIX + key + ":" + page);
}

function setCachedPageCtx(key, page, ctx) {
    if (ctx) setSessionCacheValue(WETV_PAGE_CTX_PREFIX + key + ":" + page, ctx);
}

function fetchFilterList(params, page) {
    params = params || {};
    page = Math.max(1, Number(page || 1));
    var choice = defaultFilterChoice(params.choice || {});
    var cacheKey = JSON.stringify(choice);
    var ctx = "";
    var raw = null;
    for (var current = 1; current <= page; current++) {
        if (current === 1) {
            ctx = "";
        } else {
            ctx = getSessionCacheValue(WETV_FILTER_CTX_PREFIX + cacheKey + ":" + current);
            if (!ctx && raw) {
                var prev = getFilterData(raw);
                ctx = prev.page_ctx || "";
            }
        }
        raw = fetchFilteredRaw(choice, ctx);
        var data = getFilterData(raw);
        if (data.page_ctx) setSessionCacheValue(WETV_FILTER_CTX_PREFIX + cacheKey + ":" + (current + 1), data.page_ctx);
    }
    var filterData = getFilterData(raw);
    var posters = isArray(filterData.posters) ? filterData.posters : [];
    var cards = [];
    for (var i = 0; i < posters.length; i++) {
        var card = buildCardFromFilterPoster(posters[i]);
        if (card) cards.push(card);
    }
    return {
        items: dedupeCards(cards),
        next: filterData.has_next_page && filterData.page_ctx ? String(page + 1) : null
    };
}

function fetchFilteredRaw(choice, pageCtx) {
    var url = appendQuery(WETV_FILTER_API, {
        vappid: "92089330",
        vsecret: "cd21b1cef4d2ac7d600e5d3e4f1b1fb612a31b4c6ccf5c8d",
        video_appid: WETV_VIDEO_APPID,
        ver: 1
    }, false);
    return postJson(url, { user_choice: choice || defaultFilterChoice({}), page_ctx: pageCtx || "" }, WETV_BASE + WETV_LANG_PATH + "/explorar");
}

function getFilterData(json) {
    return json && json.data && json.data.data ? json.data.data : {};
}

function buildCardsFromModules(modules) {
    var cards = [];
    if (!isArray(modules)) return cards;
    for (var i = 0; i < modules.length; i++) {
        var module = modules[i] || {};
        var items = module.items || module.list || [];
        if (!isArray(items)) continue;
        for (var j = 0; j < items.length; j++) {
            var card = buildCardFromItem(items[j], module);
            if (card) cards.push(card);
        }
    }
    return cards;
}

function buildCardFromItem(item, module) {
    item = item || {};
    var type = trimText(item.type || "");
    if (/^ITEM_TYPE_/i.test(type) && !/ITEM_TYPE_(ALBUM|VIDEO|SHORT|CLIP)/i.test(type)) return null;
    var cid = normalizeWetvCid(item.cid || item.cover_id || item.album_id || item.id || "");
    var vid = normalizeWetvVid(item.vid || item.video_id || item.episode_id || "");
    var title = trimText(item.title || item.main_title || item.name || item.subtitle || "");
    if (!title || (!cid && !vid)) return null;
    var link = buildPlayUrl(cid, vid, title);
    return {
        name: title,
        link: link,
        cover: normalizeImage(item.pic || item.img || item.img_url || item.poster || item.posterVt || ""),
        description: joinParts([item.subtitle || "", module && module.name || "", labelsText(item.mark_label_list || item.labels), item.film_score || ""], " · "),
        host: WETV_BASE,
        tag: firstLabelText(item.mark_label_list || item.labels)
    };
}

function buildCardFromFilterPoster(item) {
    item = item || {};
    var cid = normalizeWetvCid(item.cid || item.poster_id || "");
    var vid = firstVidFromList(item.vid || "");
    var title = trimText(item.main_title || item.title || "");
    if (!title || !cid) return null;
    return {
        name: title,
        link: buildPlayUrl(cid, vid, title),
        cover: normalizeImage(item.img_url || item.pic || ""),
        description: joinParts([item.subtitle || "", item.description || "", labelsText(item.mark_label_list)], " · "),
        host: WETV_BASE,
        tag: firstLabelText(item.mark_label_list)
    };
}

function firstVidFromList(value) {
    value = trimText(value);
    if (!value) return "";
    return normalizeWetvVid(value.split(",")[0]);
}

function firstLabelText(list) {
    var values = collectLabelTexts(list);
    return values.length ? values[0] : "";
}

function labelsText(list) {
    return collectLabelTexts(list).join(" · ");
}

function collectLabelTexts(list) {
    var out = [];
    if (isArray(list)) {
        for (var i = 0; i < list.length; i++) appendLabelText(out, list[i]);
    } else if (list && typeof list === "object") {
        for (var key in list) if (list.hasOwnProperty(key)) appendLabelText(out, list[key]);
    }
    return out;
}

function appendLabelText(out, item) {
    var value = trimText(item && (item.text || item.name || item.title) || item);
    if (value) out.push(value);
}

function normalizeWetvCid(value) {
    value = trimText(value);
    if (/^[a-z0-9]{8,40}$/i.test(value)) return value;
    return "";
}

function normalizeWetvVid(value) {
    value = cleanVid(value);
    if (/^[a-z][a-z0-9]{8,20}$/i.test(value)) return value;
    return "";
}

function firstNonEmpty(values) {
    for (var i = 0; i < values.length; i++) {
        var value = trimText(values[i]);
        if (value) return value;
    }
    return "";
}

function dedupeCards(cards) {
    var out = [];
    var seen = {};
    for (var i = 0; i < cards.length; i++) {
        var card = cards[i] || {};
        var key = card.link || card.name;
        if (!key || seen[key]) continue;
        seen[key] = true;
        out.push(card);
    }
    return out;
}

function searchWetv(key, page) {
    key = trimText(key);
    page = Number(page || 1);
    if (!key || page > 1) return { items: [], next: null };
    var slug = encodeURIComponent(key).replace(/%20/g, "%20");
    var query = "query=" + encodeURIComponent(key).replace(/%20/g, "+");
    var json = fetchWetvNextJson("search/" + slug + ".json", query, WETV_BASE + WETV_LANG_PATH + "/search/" + encodeURIComponent(key));
    var data = json && json.pageProps ? json.pageProps.data : {};
    var result = isArray(data.result) ? data.result : [];
    var cards = [];
    for (var i = 0; i < result.length; i++) {
        var card = buildSearchCard(result[i]);
        if (card) cards.push(card);
    }
    return { items: dedupeCards(cards), next: null };
}

function buildSearchCard(item) {
    item = item || {};
    var cid = normalizeWetvCid(item.cid || item.cover_id || item.id || "");
    var vid = normalizeWetvVid(item.episode_id || item.vid || item.video_id || "");
    if (!vid && isArray(item.videoDetails) && item.videoDetails.length) vid = normalizeWetvVid(item.videoDetails[0] && item.videoDetails[0].vid);
    var title = trimText(item.title || item.name || "");
    if (!title || !cid) return null;
    return {
        name: title,
        link: buildPlayUrl(cid, vid, title),
        cover: normalizeImage(item.pic || item.posterVt || item.posterHz || ""),
        description: joinParts([item.subtitle || "", item.description || "", labelsText(item.mark_label_list || item.labels)], " · "),
        host: WETV_BASE,
        tag: firstLabelText(item.mark_label_list || item.labels)
    };
}

function parseWetvInput(input) {
    if (input && typeof input === "object") {
        return {
            cid: trimText(input.cid || input.id || ""),
            vid: trimText(input.vid || input.videoId || input.episode_id || ""),
            url: normalizeUrl(input.url || input.link || input.path || "")
        };
    }
    input = trimText(input);
    var payload = safeJsonParse(input);
    if (payload) return parseWetvInput(payload);
    if (input.indexOf("wetv:track:") === 0) return parseTrackPayload(input);
    var url = normalizeUrl(input);
    var out = { cid: "", vid: "", url: url };
    var match = url.match(/\/play\/([^\/?#]+)(?:\/([^\/?#]+))?/i);
    if (match) {
        out.cid = trimText(match[1]);
        out.vid = cleanVid(trimText(match[2] || ""));
    }
    match = url.match(/\/album\/([^\/?#]+)/i);
    if (match && !out.cid) out.cid = trimText(match[1]);
    match = url.match(/\/short\/([^\/?#]+)/i);
    if (match && !out.vid) out.vid = cleanVid(trimText(match[1] || ""));
    if (!out.cid) out.cid = getQueryParam(url, "cid");
    if (!out.vid) out.vid = getQueryParam(url, "vid");
    if (!out.cid && url.indexOf("tenvideoi18n://") === 0) out.cid = getQueryParam(url, "cid");
    return out;
}

function cleanVid(value) {
    value = trimText(value);
    if (!value) return "";
    var match = value.match(/^([a-z0-9]+)/i);
    return match && match[1] ? match[1] : value;
}

function ensureWetvIds(input) {
    var ids = parseWetvInput(input);
    if (!ids.cid && ids.vid) {
        var info = fetchPlayData("", ids.vid);
        ids.cid = trimText(info.coverInfo && info.coverInfo.cid || "");
    }
    if (!ids.cid) throw new Error("Không xác định được cid WeTV");
    if (!ids.vid) {
        var data = fetchPlayData(ids.cid, "");
        ids.vid = firstVideoId(data);
    }
    return ids;
}

function firstVideoId(playData) {
    if (playData && isArray(playData.videoList) && playData.videoList.length) return trimText(playData.videoList[0] && (playData.videoList[0].vid || playData.videoList[0].id || playData.videoList[0].video_id));
    if (playData && playData.coverInfo && isArray(playData.coverInfo.videoIdList) && playData.coverInfo.videoIdList.length) return trimText(playData.coverInfo.videoIdList[0]);
    return "";
}

function buildPlayUrl(cid, vid, title) {
    cid = trimText(cid);
    vid = trimText(vid);
    var url = WETV_BASE + WETV_LANG_PATH + "/play/" + encodeURIComponent(cid);
    if (vid) url += "/" + encodeURIComponent(vid);
    return url;
}

function fetchVideosByIds(ids, pageUrl) {
    var out = [], batch = [];
    for (var i = 0; i < ids.length; i++) {
        if (ids[i] && batch.indexOf(ids[i]) < 0) batch.push(ids[i]);
        if (batch.length === 40 || i === ids.length - 1) {
            try {
                var j = fetchJson(WETV_API_BASE + "/getVideoByVids?vidList=" + encodeURIComponent(batch.join("_")), { headers: { Referer: pageUrl || WETV_BASE + WETV_LANG_PATH } });
                var rows = j.data || j.response || [];
                if (isArray(rows)) for (var k = 0; k < rows.length; k++) out.push(rows[k]);
            } catch (e) {}
            batch = [];
        }
    }
    return out;
}
function fetchPlayData(cid, vid, preJson) {
    var json = (preJson && typeof preJson === "object") ? preJson : (fetchPlayPayload(cid, vid) || {});
    /* API hiện tại trả payload trong data; bản cũ dùng playData. */
    var playData = json.data || json.playData || {};
    if (playData.msg && !playData.coverInfo) throw new Error("WeTV lỗi: " + playData.msg);
    /* /play thường chỉ trả 40 tập. video_ids_country chứa toàn bộ danh sách. */
    var cover = playData.coverInfo || {}, raw = String(cover.video_ids_country || "");
    var allIds = raw ? raw.split(/[,|_\s]+/) : [];
    if (allIds.length > (playData.videoList || []).length) {
        var extra = fetchVideosByIds(allIds, buildPlayUrl(cid, vid));
        if (extra.length) playData.videoList = extra;
    }
    playData.__rec = json.rec || [];
    playData.__hot = json.hot || [];
    return playData;
}

function fetchPlayPayload(cid, vid) {
    return fetchJson(appendQuery(WETV_API_BASE + "/play", { cid: cid || "", vid: vid || "" }, false), {
        headers: { Referer: buildPlayUrl(cid, vid) }
    });
}

function buildWetvDetail(input) {
    var ids = parseWetvInput(input);
    var playData = fetchPlayData(ids.cid, ids.vid);
    var cover = playData.coverInfo || {};
    var title = trimText(cover.title || cover.secondTitle || "WeTV");
    var video = currentVideoInfo(playData, ids.vid);
    var path = buildPlayUrl(cover.cid || ids.cid, video.vid || ids.vid, title);
    return {
        bookId: path,
        name: title,
        cover: normalizeImage(cover.posterVt || cover.posterHz || video.pic_640_360 || ""),
        author: joinParts([cover.director || "", cover.actorNames || cover.actors || ""], " · ") || "WeTV",
        description: htmlDescription(cover.description || cover.secondTitle || ""),
        detail: buildDetailHtml(cover, video),
        host: WETV_BASE,
        path: path,
        ongoing: isOngoingCover(cover),
        format: Number(cover.episodeAll || 0) > 1 || isArray(playData.videoList) && playData.videoList.length > 1 ? "series" : "single",
        type: "video",
        genres: buildGenreLinks(joinParts([cover.category || "", cover.mainGenres || "", cover.subGenres || ""], ",")),
        suggests: buildSuggestEntries(playData)
    };
}

function currentVideoInfo(playData, vid) {
    if (playData && isArray(playData.videoList)) {
        for (var i = 0; i < playData.videoList.length; i++) {
            if (trimText(playData.videoList[i] && (playData.videoList[i].vid || playData.videoList[i].id || playData.videoList[i].video_id)) === trimText(vid)) return playData.videoList[i] || {};
        }
        return playData.videoList[0] || {};
    }
    return playData && playData.videoInfo ? playData.videoInfo : {};
}

function buildDetailHtml(cover, video) {
    var rows = [];
    appendDetailRow(rows, "Tên gốc", cover.secondTitle || "");
    appendDetailRow(rows, "Điểm", cover.score || "");
    appendDetailRow(rows, "Cập nhật", cover.updateInfo || cover.episodeUpdatedText || "");
    appendDetailRow(rows, "Số tập", cover.episodeAll ? (cover.episodeUpdated ? cover.episodeUpdated + "/" + cover.episodeAll : cover.episodeAll) : "");
    appendDetailRow(rows, "Năm", cover.year || "");
    appendDetailRow(rows, "Khu vực", cover.areaName || "");
    appendDetailRow(rows, "Thể loại", joinParts([cover.category || "", cover.mainGenres || "", cover.subGenres || ""], " · "));
    appendDetailRow(rows, "Đạo diễn", cover.director || "");
    appendDetailRow(rows, "Diễn viên", cover.actorNames || cover.actors || "");
    appendDetailRow(rows, "Tập đang chọn", video && video.title || "");
    return rows.join("");
}

function appendDetailRow(rows, label, value) {
    value = trimText(value);
    if (value) rows.push("<p><b>" + htmlEscape(label) + ":</b> " + htmlEscape(value) + "</p>");
}

function isOngoingCover(cover) {
    cover = cover || {};
    var all = Number(cover.episodeAll || 0);
    var updated = Number(cover.episodeUpdated || 0);
    if (all && updated) return updated < all;
    return /cập nhật|update|đang/i.test(trimText(cover.updateInfo || ""));
}

function buildGenreLinks(text) {
    var parts = String(text || "").split(/[\/,|]/);
    var out = [];
    for (var i = 0; i < parts.length; i++) {
        var title = trimText(parts[i]);
        if (title && !/^\d+$/.test(title)) out.push({ title: title, input: title, script: "search.js" });
    }
    return out;
}

function buildSuggestEntries(playData) {
    playData = playData || {};
    var cover = playData.coverInfo || {};
    var currentCid = normalizeWetvCid(cover.cid || "");
    var suggests = [];
    appendSuggestEntry(suggests, "Có thể bạn sẽ thích", buildOfficialAlbumCards(playData.__rec, "Có thể bạn sẽ thích", currentCid));
    appendSuggestEntry(suggests, "Tác phẩm liên quan", buildActorWorkCards(playData.actorInfoList, currentCid));
    return suggests;
}

function appendSuggestEntry(out, title, cards) {
    cards = dedupeCards(isArray(cards) ? cards : []).slice(0, 40);
    if (!cards.length) return;
    var input = buildListInput("suggest", { cards: cards });
    var key = WETV_SUGGEST_CACHE_PREFIX + new Date().getTime() + ":" + randomHex(8);
    if (setSessionCacheValue(key, JSON.stringify(cards))) input = buildListInput("suggest_cache", { key: key });
    out.push({ title: title, input: input, script: "gen.js" });
}

function buildOfficialAlbumCards(list, moduleTitle, skipCid) {
    var out = [];
    appendCardsFromAlbumArray(out, list, { name: moduleTitle || "" }, skipCid);
    return dedupeCards(out);
}

function buildActorWorkCards(actorInfoList, skipCid) {
    var out = [];
    if (!isArray(actorInfoList)) return out;
    for (var i = 0; i < actorInfoList.length; i++) {
        var actor = actorInfoList[i] || {};
        var title = trimText(actor.name || actor.actorName || actor.title || "Diễn viên");
        appendCardsFromAlbumArray(out, actor.workInfo || actor.work_info || actor.works || actor.videoList, { name: title }, skipCid);
    }
    return dedupeCards(out);
}

function appendCardsFromAlbumArray(out, list, module, skipCid) {
    if (!isArray(list)) return;
    for (var i = 0; i < list.length; i++) {
        var item = list[i] || {};
        var cid = normalizeWetvCid(item.cid || item.cover_id || item.album_id || item.id || "");
        if (skipCid && cid && cid === skipCid) continue;
        var card = buildCardFromItem(item, module || {});
        if (card) out.push(card);
    }
}

function buildWetvToc(input) {
    var ids = parseWetvInput(input);
    var playData = fetchPlayData(ids.cid, ids.vid);
    var cover = playData.coverInfo || {};
    var cid = trimText(cover.cid || ids.cid);
    var pageUrl = buildPlayUrl(cid, ids.vid);
    var items = [];
    var videos = isArray(playData.videoList) ? playData.videoList : [];
    if (!videos.length && ids.vid) videos = [{ vid: ids.vid, title: cover.title || "Phát video" }];
    if (videos.length > 1 || playData.clipsList && playData.clipsList.length) items.push({ name: "Danh sách tập", url: "", type: "section", host: WETV_BASE });
    appendTocVideos(items, videos, cid, false);
    if (isArray(playData.clipsList) && playData.clipsList.length) {
        var clipVideos = fetchClipVideos(playData.clipsList, pageUrl);
        if (!clipVideos.length) clipVideos = playData.clipsList;
        var clips = [];
        appendTocVideos(clips, clipVideos, cid, true);
        if (clips.length) {
            items.push({ name: "Clip / hậu trường", url: "", type: "section", host: WETV_BASE });
            for (var c = 0; c < clips.length; c++) items.push(clips[c]);
        }
    }
    return items;
}

function fetchClipVideos(list, pageUrl) {
    var ids = [];
    var seen = {};
    for (var i = 0; isArray(list) && i < list.length; i++) {
        var vid = trimText(typeof list[i] === "string" ? list[i] : list[i] && (list[i].vid || list[i].video_id || list[i].id));
        if (!vid || seen[vid]) continue;
        seen[vid] = true;
        ids.push(vid);
    }
    if (!ids.length) return [];
    try {
        var json = fetchJson(WETV_API_BASE + "/getVideoByVids?vidList=" + encodeURIComponent(ids.join("_")), {
            headers: { Referer: pageUrl || (WETV_BASE + WETV_LANG_PATH) }
        });
        return isArray(json.response) ? json.response : [];
    } catch (e) {
        return [];
    }
}

function appendTocVideos(items, list, fallbackCid, clip) {
    var seen = {};
    for (var i = 0; i < list.length; i++) {
        var item = list[i] || {};
        var vid = trimText(typeof item === "string" ? item : item.vid || item.video_id || item.id || "");
        if (!vid || seen[vid]) continue;
        seen[vid] = true;
        var cid = trimText(item.cid || item.cover_id || fallbackCid || "");
        var name = episodeName(item, clip);
        items.push({
            name: name,
            url: buildPlayUrl(cid, vid, name),
            host: WETV_BASE,
            description: joinParts([clip ? "Clip" : "", item.duration ? secondsToText(item.duration) : "", isVipVideo(item) ? "VIP" : "", item.isFree === true ? "Free" : ""], " · "),
            cover: normalizeImage(item.pic_640_360 || item.pic || item.img || ""),
            pay: isVipVideo(item)
        });
    }
}

function episodeName(item, clip) {
    item = item || {};
    if (typeof item === "string") return clip ? "Clip" : "Phát video";
    var title = trimText(item.title || item.name || "");
    var episode = trimText(item.episode || item.episode_number || "");
    if (title) return title;
    if (episode) return (clip ? "Clip " : "Tập ") + episode;
    return clip ? "Clip" : "Phát video";
}

function isVipVideo(item) {
    if (!item) return false;
    if (item.isFree === true) return false;
    if (item.isFree === false) return true;
    return /vip|rent|paid/i.test(labelsText(item.mark_label_list || item.labels || [])) || Number(item.payStatus || item.defaultPayStatus || item.pay_status || item.final_pay_status || 0) === 1 || Number(item.pay_status || item.final_pay_status || 0) === 6;
}

function isTrailerOrClip(item) {
    item = item || {};
    if (Number(item.is_trailer || item.isTrailer || 0) === 1) return true;
    var category = Number(item.c_category_value || item.category_value || 0);
    if (category && category !== 10470) return true;
    var text = [item.title, item.name, item.subtitle, labelsText(item.mark_label_list || item.labels || [])].join(" ");
    return /teaser|trailer|preview|bonus\s*clip|highlight|clip|片花|预告/i.test(text);
}

function secondsToText(value) {
    var seconds = Number(value || 0);
    if (!seconds) return "";
    var h = Math.floor(seconds / 3600);
    var m = Math.floor(seconds % 3600 / 60);
    var s = Math.floor(seconds % 60);
    if (h) return h + ":" + pad2(m) + ":" + pad2(s);
    return m + ":" + pad2(s);
}

function pad2(value) {
    value = String(Math.max(0, Number(value || 0)));
    return value.length < 2 ? "0" + value : value;
}

function buildWetvChapTracks(input) {
    var ids = ensureWetvIds(input);
    var pageUrl = buildPlayUrl(ids.cid, ids.vid);
    var info = fetchGetVinfo({ cid: ids.cid, vid: ids.vid, defn: "", pageUrl: pageUrl });
    var defs = selectWetvDefinitions(info);
    if (!defs.length) defs = fallbackDefinitions();
    var tracks = [];
    for (var i = 0; i < defs.length; i++) {
        var def = defs[i] || {};
        var title = qualityDisplayName(def);
        tracks.push({
            title: title,
            data: buildTrackPayload({
                cid: ids.cid,
                vid: ids.vid,
                defn: trimText(def.name || def.sname || ""),
                label: title,
                pageUrl: pageUrl,
                nonce: new Date().getTime() + ":" + i + ":" + randomHex(4)
            }),
            host: WETV_PLAY_BASE
        });
    }
    return tracks;
}

function selectWetvDefinitions(info) {
    var list = info && info.fl && isArray(info.fl.fi) ? info.fl.fi : [];
    var enabled = getEnabledQualityMap();
    var out = [];
    var seen = {};
    for (var i = list.length - 1; i >= 0; i--) {
        var def = list[i] || {};
        var name = trimText(def.name || def.sname || "");
        if (!name || seen[name] || !enabled[name]) continue;
        seen[name] = true;
        out.push(def);
    }
    out.sort(compareWetvDefinition);
    return out;
}

function compareWetvDefinition(a, b) {
    var avip = Number(a && a.lmt || 0) ? 1 : 0;
    var bvip = Number(b && b.lmt || 0) ? 1 : 0;
    if (avip !== bvip) return avip - bvip;
    return qualityRank(b) - qualityRank(a);
}

function qualityRank(def) {
    var name = trimText(def && (def.name || def.sname) || "");
    var ranks = { ld: 1, sd: 2, hd: 3, shd: 4, fhd: 5, uhd: 6, hdr10: 7, dolby: 8 };
    return ranks[name] || 0;
}

function fallbackDefinitions() {
    var enabled = getEnabledQualityMap();
    var names = ["fhd", "shd", "hd", "sd"];
    var out = [];
    for (var i = 0; i < names.length; i++) if (enabled[names[i]]) out.push({ name: names[i], cname: WETV_QUALITY_LABELS[names[i]] });
    return out;
}

function getEnabledQualityMap() {
    return {
        sd: getConfigBoolean("wetvQuality360p", false),
        hd: getConfigBoolean("wetvQuality480p", false),
        shd: getConfigBoolean("wetvQuality720p", true),
        fhd: getConfigBoolean("wetvQuality1080p", true),
        uhd: getConfigBoolean("wetvQuality4k", false)
    };
}

function qualityDisplayName(def) {
    def = def || {};
    var name = trimText(def.name || def.sname || "");
    var label = trimText(def.cname || def.resolution || WETV_QUALITY_LABELS[name] || name || "HLS");
    var notes = [];
    if (Number(def.lmt || 0)) notes.push("VIP");
    if (Number(def.sl || 0)) notes.push("khuyến nghị");
    return joinParts([label, notes.join(" · ")], " · ");
}

function getGlobalConfigValue(name) {
    try {
        if (typeof globalThis !== "undefined" && globalThis && typeof globalThis[name] !== "undefined") return globalThis[name];
    } catch (e) {}
    try {
        var root = (function () { return this; })();
        if (root && typeof root[name] !== "undefined") return root[name];
    } catch (e2) {}
    try {
        return (0, eval)("typeof " + name + " !== 'undefined' ? " + name + " : null");
    } catch (e3) {}
    return null;
}

function getConfigBoolean(name, defaultValue) {
    var value = getGlobalConfigValue(name);
    if (value == null || value === "") return !!defaultValue;
    if (value === true || value === false) return value;
    if (typeof value === "number") return value !== 0;
    value = trimText(value).toLowerCase();
    if (/^(1|true|yes|on|bật|bat)$/i.test(value)) return true;
    if (/^(0|false|no|off|tắt|tat)$/i.test(value)) return false;
    return !!defaultValue;
}

function buildWetvNativeTrack(input) {
    var payload = parseTrackPayload(input);
    var ids = ensureWetvIds(payload);
    var pageUrl = trimText(payload.pageUrl || buildPlayUrl(ids.cid, ids.vid));
    var info = fetchGetVinfo({ cid: ids.cid, vid: ids.vid, defn: payload.defn || "", pageUrl: pageUrl });
    var vi = info && info.vl && isArray(info.vl.vi) ? info.vl.vi[0] : null;
    if (!vi) throw formatGetvinfoError(info);
    var mediaUrl = selectPlayableMediaUrl(vi, pageUrl);
    if (!mediaUrl) throw new Error("WeTV chưa trả URL phát cho track này");
    var subtitles = buildWetvSubtitleTracks(info.sfl, pageUrl);
    var headers = buildMediaHeaders(mediaUrl, pageUrl);
    var track = {
        data: mediaUrl,
        type: "native",
        mimeType: "application/x-mpegURL",
        host: getUrlOrigin(mediaUrl) || WETV_PLAY_BASE,
        headers: headers,
        timeSkip: []
    };
    if (subtitles.length) {
        track.subtitles = subtitles;
        track.subtitleTracks = subtitles;
        track.subtitle = subtitles[0].url || subtitles[0].data || "";
        track.subtitleType = "vtt";
    }
    return track;
}

function selectFullLengthVideo(info) {
  var list = info && info.vl && isArray(info.vl.vi) ? info.vl.vi : [];
  if (!list.length) return null;
  var best = list[0], bestScore = -1;
  for (var i = 0; i < list.length; i++) {
    var x = list[i] || {}, s = 0;
    var text = JSON.stringify(x).toLowerCase();
    if (/trailer|preview|clip|sample|highlight|片花/.test(text)) s -= 100;
    if (/full|正片|episode|全集/.test(text)) s += 50;
    if (x.duration || x.duration_ms || x.tl) s += Math.min(30, Number(x.duration || x.duration_ms || x.tl) / 100);
    if (x.ul && isArray(x.ul.ui)) s += 10;
    if (s > bestScore) { bestScore = s; best = x; }
  }
  return best;
}
function selectPlayableMediaUrl(vi, pageUrl) {
    if (vi && vi.ul && isArray(vi.ul.ui)) {
        for (var i = 0; i < vi.ul.ui.length; i++) {
            var url = normalizeUrl(vi.ul.ui[i] && vi.ul.ui[i].url || "");
            if (/^https?:\/\//i.test(url)) return url;
        }
    }
    return "";
}

function probePlayableMediaUrl(mediaUrl, pageUrl) {
    try {
        var result = fetchText(mediaUrl, { headers: buildMediaHeaders(mediaUrl, pageUrl), rawHeaders: true });
        return !!(result && result.ok);
    } catch (e) {
        return false;
    }
}

function buildMediaHeaders(mediaUrl, pageUrl) {
    var cookie = buildMediaCookieHeader(mediaUrl);
    var userAgent = getWetvUserAgent();
    var headers = {
        Accept: "*/*",
        "Accept-Language": "vi,en;q=0.9,en-US;q=0.8,zh-CN;q=0.7,zh;q=0.6",
        DNT: "1",
        Origin: WETV_BASE,
        Referer: pageUrl || (WETV_BASE + WETV_LANG_PATH),
        "Sec-Fetch-Dest": "empty",
        "Sec-Fetch-Mode": "cors",
        "Sec-Fetch-Site": "cross-site"
    };
    if (userAgent) headers["User-Agent"] = userAgent;
    if (cookie) headers.Cookie = cookie;
    return headers;
}

function fetchGetVinfo(args) {
    args = args || {};
    var cid = trimText(args.cid || "");
    var vid = trimText(args.vid || "");
    if (!vid) throw new Error("Thiếu vid WeTV");
    var guid = getWetvGuid();
    var pageUrl = args.pageUrl || buildPlayUrl(cid, vid);
    var cookie = buildAllWetvCookieHeader(WETV_PLAY_BASE);
    var ckey = buildWetvCkey8({
        vid: vid,
        ts: Math.floor(new Date().getTime() / 1000),
        appVer: WETV_APP_VER,
        guid: guid,
        platform: WETV_PLATFORM,
        h38: getCookieValue(cookie, "_qimei_h38")
    });
    var params = {
        charge: 0,
        otype: "json",
        defnpayver: 0,
        spau: 1,
        spaudio: 1,
        spwm: 1,
        sphls: 1,
        spm3u8tag: 67,
        spmasterm3u8: 3,
        host: "wetv.vip",
        refer: "wetv.vip",
        ehost: pageUrl,
        sphttps: 1,
        encryptVer: "8.5",
        cKey: ckey.cKey,
        clip: 4,
        guid: guid,
        flowid: randomHex(32),
        platform: WETV_PLATFORM,
        sdtfrom: WETV_SDTFROM,
        appVer: WETV_APP_VER,
        unid: "",
        auth_from: "",
        auth_ext: "",
        vid: vid,
        defn: trimText(args.defn || ""),
        fhdswitch: 0,
        dtype: 3,
        spsrt: 3,
        spcaptiontrack: 1,
        tm: ckey.tm,
        lang_code: WETV_LANG_CODE,
        logintoken: buildLoginToken(cookie),
        qimei: "",
        spgzip: 1,
        spcaptiontype: 1,
        cmd: 2,
        appctrl: 0,
        country_code: WETV_COUNTRY_CODE,
        cid: cid,
        drm: 0,
        multidrm: 0,
        callback: "QZOutputJson"
    };
    var url = WETV_PLAY_BASE + "/getvinfo?" + buildQuery(params, true);
    var result = fetchJson(url, {
        headers: {
            Referer: pageUrl,
            Origin: WETV_BASE,
            Cookie: cookie
        }
    });
    if (!result || Number(result.em || 0) !== 0) throw formatGetvinfoError(result);
    return result;
}

function formatGetvinfoError(info) {
    info = info || {};
    var em = Number(info.em || 0);
    var exem = Number(info.exem || 0);
    var msg = trimText(info.msg || info.exemsg || "");
    if (em === 85 || /ckey/i.test(msg)) return new Error("WeTV báo cKey không hợp lệ");
    if (/vip|pay|purchase|subscribe/i.test(msg) || em === 10201 || exem === -403) return new Error("Video WeTV cần đăng nhập/VIP. Hãy đăng nhập trong trình duyệt rồi thử lại.");
    if (/login|cookie|auth/i.test(msg)) return new Error("WeTV yêu cầu cookie đăng nhập. Hãy đăng nhập trong trình duyệt.");
    if (/region|country|area|copyright/i.test(msg) || em === 2 || em === 3) return new Error("Video WeTV bị giới hạn khu vực/bản quyền");
    return new Error("WeTV lỗi phát video" + (em ? " " + em : "") + (exem ? "/" + exem : "") + (msg ? ": " + msg : ""));
}

function buildLoginToken(cookie) {
    cookie = normalizeCookieHeader(cookie);
    if (!getCookieValue(cookie, "main_login")) return "";
    var token = {
        main_login: getCookieValue(cookie, "main_login"),
        access_token: getCookieValue(cookie, "access_token"),
        appid: getCookieValue(cookie, "appid"),
        vusession: getCookieValue(cookie, "vusession"),
        openid: getCookieValue(cookie, "openid"),
        vuserid: getCookieValue(cookie, "vuserid"),
        video_guid: getCookieValue(cookie, "video_guid") || getWetvGuid()
    };
    return JSON.stringify(token);
}

function buildWetvCkey8(input) {
    if (typeof CryptoJS === "undefined" || !CryptoJS || !CryptoJS.AES) throw new Error("Thiếu CryptoJS cho WeTV cKey");
    input = input || {};
    var nonce = randomWetvNonce(11);
    var obj = {
        vid: trimText(input.vid || ""),
        sdkVer: "1.0.1",
        nonce: nonce,
        rand: CryptoJS.MD5(nonce + "1234").toString().substring(0, 8),
        appVer: trimText(input.appVer || WETV_APP_VER),
        guid: trimText(input.guid || getWetvGuid()),
        platform: trimText(input.platform || WETV_PLATFORM),
        ts: String(input.ts || Math.floor(new Date().getTime() / 1000)),
        h38: trimText(input.h38 || ""),
        sj: trimText(input.secJSON || ""),
        bj: trimText(input.busJSON || ""),
        os: JSON.stringify({})
    };
    var key = CryptoJS.enc.Hex.parse("2A5AA60178AA6C8DA662E443773A6C4E");
    var iv = CryptoJS.enc.Hex.parse("CFAC216FAA2D396013575D4055C63350");
    var encrypted = CryptoJS.AES.encrypt(JSON.stringify(obj), key, {
        iv: iv,
        mode: CryptoJS.mode.CBC,
        padding: CryptoJS.pad.Pkcs7
    });
    return {
        tm: obj.ts,
        cKey: "--01" + encrypted.ciphertext.toString().toUpperCase()
    };
}

function randomWetvNonce(length) {
    var chars = "ABCEFGHIJKLNOPQRSTVWXYZabcefgijklmnpqrsuvwxz0124679";
    var out = "";
    for (var i = 0; i < length; i++) out += chars.charAt(Math.floor(Math.random() * chars.length));
    return out;
}

function buildWetvSubtitleTracks(sfl, pageUrl) {
    var list = sfl && isArray(sfl.fi) ? sfl.fi : [];
    var ordered = orderSubtitleTracks(list);
    var out = [];
    var seen = {};
    for (var i = 0; i < ordered.length && out.length < 4; i++) {
        var item = ordered[i] || {};
        var url = normalizeSubtitleUrl(item);
        if (!url || seen[url]) continue;
        seen[url] = true;
        var headers = buildMediaHeaders(url, pageUrl);
        var dataUrl = /^https?:\/\//i.test(url) ? "" : fetchVttDataUrl(url, headers);
        var source = dataUrl || url;
        var sub = {
            title: subtitleTitle(item),
            label: subtitleTitle(item),
            language: trimText(item.lang || ""),
            lang: trimText(item.lang || ""),
            url: source,
            data: source,
            sourceUrl: url,
            type: "vtt",
            subtitleType: "vtt",
            selected: !!item.selected
        };
        if (!dataUrl) sub.headers = headers;
        out.push(sub);
    }
    return out;
}

function fetchVttDataUrl(url, headers) {
    try {
        var result = fetchText(url, { headers: headers || {}, rawHeaders: true });
        if (!result || !result.ok || !result.text) return "";
        var text = String(result.text || "").replace(/^\uFEFF/, "");
        if (!/^WEBVTT/i.test(text)) return "";
        var encoded = base64EncodeUtf8(text);
        return encoded ? "data:text/vtt;base64," + encoded : "";
    } catch (e) {
        return "";
    }
}

function base64EncodeUtf8(text) {
    text = String(text == null ? "" : text);
    try {
        if (typeof CryptoJS !== "undefined" && CryptoJS && CryptoJS.enc && CryptoJS.enc.Base64) {
            return CryptoJS.enc.Base64.stringify(CryptoJS.enc.Utf8.parse(text));
        }
    } catch (e) {}
    try {
        if (typeof btoa === "function") return btoa(unescape(encodeURIComponent(text)));
    } catch (e2) {}
    return "";
}

function orderSubtitleTracks(list) {
    var copy = [];
    for (var i = 0; i < list.length; i++) if (list[i]) copy.push(list[i]);
    var out = [];
    appendFirstSubtitlePriority(out, copy, 0);
    appendFirstSubtitlePriority(out, copy, 1);
    appendFirstSubtitlePriority(out, copy, 2);
    appendOriginalSubtitle(out, copy);
    if (!out.length && copy.length) out.push(copy[0]);
    return out;
}

function appendFirstSubtitlePriority(out, list, priority) {
    for (var i = 0; i < list.length; i++) {
        if (subtitlePriority(list[i]) === priority) {
            appendSubtitleUnique(out, list[i]);
            return;
        }
    }
}

function appendOriginalSubtitle(out, list) {
    for (var i = 0; i < list.length; i++) {
        if (isOriginalSubtitle(list[i])) {
            appendSubtitleUnique(out, list[i]);
            return;
        }
    }
}

function isOriginalSubtitle(item) {
    if (!item || subtitlePriority(item) <= 2) return false;
    return !!(item.selected || item.original || item.isOriginal || item.is_original || item.origin || item.is_origin);
}

function appendSubtitleUnique(out, item) {
    var key = normalizeSubtitleUrl(item) || subtitleTitle(item);
    for (var i = 0; i < out.length; i++) if ((normalizeSubtitleUrl(out[i]) || subtitleTitle(out[i])) === key) return;
    out.push(item);
}

function subtitlePriority(item) {
    item = item || {};
    var lang = trimText(item.lang || item.language || item.name || "").toLowerCase().replace("-", "_");
    var name = trimText(item.name || "").toLowerCase();
    if (/^vi(?:_|$)/.test(lang) || /tiếng việt|vietnam|viet/.test(name)) return 0;
    if (/^zh(?:_|$)/.test(lang) || /trung|chinese|中文|简体|繁體/.test(name)) return 1;
    if (/^en(?:_|$)/.test(lang) || /anh|english/.test(name)) return 2;
    if (item.selected) return 3;
    return 10;
}

function subtitleTitle(item) {
    return trimText(item && (item.name || item.lang || item.language) || "Phụ đề");
}

function normalizeSubtitleUrl(item) {
    item = item || {};
    var url = normalizeUrl(item.url || item.data || "");
    if (!url && item.urlList && isArray(item.urlList.ui) && item.urlList.ui.length) url = normalizeUrl(item.urlList.ui[0].url || "");
    if (!/^https?:\/\//i.test(url)) return "";
    url = url.replace(/^http:\/\//i, "https://");
    if (/\.vtt\.m3u8(?:[?#].*)?$/i.test(url)) return url.replace(/\.m3u8(?:[?#].*)?$/i, "");
    return url;
}


/* VAX Native adapter for the WeTV engine above. */
var VAX_WETV_BASE = "https://wetv.vip";
var VAX_WETV_UA = "Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/120.0.0.0 Mobile Safari/537.36";

function vaxJson(value) { try { return JSON.stringify(value); } catch (e) { return "{}"; } }
function vaxLog(s) { try { console.log("[WeTV] " + s); } catch (e) {} }
function vaxPipe(url, data) { return url + "|data:" + encodeURIComponent(JSON.stringify(data || {})); }
function vaxPipeData(url) {
  var m = String(url || "").split("|data:");
  if (m.length < 2) return {};
  try { return JSON.parse(decodeURIComponent(m.slice(1).join("|data:"))); } catch (e) { return {}; }
}
function vaxPage(url) {
  var d = vaxPipeData(url); return Math.max(1, parseInt(d.page, 10) || 1);
}
function vaxFetch(url, opts) {
  opts = opts || {}; opts.headers = opts.headers || {};
  if (!opts.headers["User-Agent"]) opts.headers["User-Agent"] = VAX_WETV_UA;
  if (!opts.headers.Accept) opts.headers.Accept = "application/json, text/plain, */*";
  var r = httpRequest(url, opts);
  if (!r || !r.isSuccessful) throw new Error("HTTP " + (r && r.status || 0));
  return String(r.body || "");
}
function vaxFetchJson(url, opts) {
  var s = vaxFetch(url, opts).replace(/^\s*[\w$.]+\(/, "").replace(/\);?\s*$/, "");
  var j = safeJsonParse(s); if (!j) throw new Error("WeTV JSON không hợp lệ"); return j;
}
function vaxNativeCard(item) {
  item = item || {};
  var cid = trimText(item.cid || item.cover_id || item.album_id || item.id || "");
  var vid = trimText(item.vid || item.video_id || item.episode_id || "");
  if (!cid) return null;
  return { id: cid, title: trimText(item.title || item.name || item.cover_name || "WeTV"),
    posterUrl: normalizeImage(item.pic || item.posterVt || item.posterHz || item.img || item.cover || ""),
    backdropUrl: normalizeImage(item.pic_640_360 || item.pic || ""),
    description: trimText(item.description || item.desc || item.subtitle || ""),
    year: trimText(item.year || ""), quality: "HD", episode_current: trimText(item.episode || item.episodeUpdated || ""),
    lang: "Tiếng Việt", datasend: vaxJson({ cid: cid, vid: vid }) };
}
function vaxListResult(data, page) {
  var cards = [];
  var modules = data && data.modules || [];
  for (var i = 0; i < modules.length; i++) {
    var list = modules[i].albumList || modules[i].videoList || modules[i].list || modules[i].items || [];
    if (!isArray(list)) continue;
    for (var j = 0; j < list.length; j++) { var c = vaxNativeCard(list[j]); if (c) cards.push(c); }
  }
  if (!cards.length && data && isArray(data.result)) for (var k = 0; k < data.result.length; k++) { var x = vaxNativeCard(data.result[k]); if (x) cards.push(x); }
  var seen = {}, out = []; for (var n = 0; n < cards.length; n++) if (!seen[cards[n].id]) { seen[cards[n].id] = 1; out.push(cards[n]); }
  return { items: out, pagination: { currentPage: page, totalPages: data && (data.has_next_page ? page + 1 : page) } };
}
function getManifest() { return vaxJson({ id: "wetv_native", name: "WeTV", version: "1.0.1", author: "VAX", description: "WeTV quốc tế", baseUrl: VAX_WETV_BASE, referrer: VAX_WETV_BASE + "/", loginUrl: VAX_WETV_BASE + "/vi", iconUrl: VAX_WETV_BASE + "/favicon.ico", isEnabled: true, isAdult: false, type: "MOVIE", layoutType: "HORIZONTAL", playerType: "exoplayer", subtitleCat: false, adblock: true, debug: true }); }
function getHomeSections() { return vaxJson([{ slug: "1001", title: "Đề xuất", type: "Horizontal" }, { slug: "10274", title: "Phim truyền hình", type: "Horizontal" }, { slug: "10276", title: "Phim điện ảnh", type: "Horizontal" }, { slug: "10277", title: "Anime", type: "Horizontal" }, { slug: "10373", title: "Miễn phí", type: "Grid" }]); }
function getPrimaryCategories() { return vaxJson([{ name: "Phim truyền hình", slug: "10274" }, { name: "Phim điện ảnh", slug: "10276" }, { name: "Anime", slug: "10277" }, { name: "Miễn phí", slug: "10373" }]); }
function getFilterConfig() { return vaxJson({}); }
function getUrlList(slug, filtersJson) { var id = String(slug || "1001").replace(/[^0-9]/g, "") || "1001"; var path = id === "1001" ? "/vi" : ("/vi/channel/" + encodeURIComponent(id) + "?id=" + encodeURIComponent(id)); return vaxPipe(VAX_WETV_BASE + path, { mode: "channel", id: id, page: 1 }); }
function getUrlSearch(keyword, filtersJson) { return vaxPipe(VAX_WETV_BASE + "/vi/search", { mode: "search", key: String(keyword || ""), page: 1 }); }
function getUrlDetail(slug, datasend) { var d = datasend || {}; if (typeof d === "string") d = safeJsonParse(d) || {}; var id = String(slug || d.cid || ""); if (/^https?:\/\//i.test(id)) return id; return vaxPipe(WETV_API_BASE + "/play?cid=" + encodeURIComponent(id) + (d.vid ? "&vid=" + encodeURIComponent(d.vid) : ""), { mode: "detail", cid: id, vid: d.vid || "" }); }
function getUrlCategories() { return ""; } function getUrlCountries() { return ""; } function getUrlYears() { return ""; }
function vaxSharedCard(item) {
  item = item || {};
  var link = String(item.link || ""), p = parseWetvInput(link), id = p.cid || String(item.id || "");
  if (!id) return null;
  return { id: id, title: trimText(item.name || item.title || "WeTV"), posterUrl: normalizeImage(item.cover || item.posterUrl || ""), backdropUrl: normalizeImage(item.cover || item.backdropUrl || ""), description: trimText(item.description || ""), quality: "HD", lang: "Tiếng Việt", datasend: vaxJson({ cid: id, vid: p.vid || "" }) };
}
function parseListResponse(html, apiUrl) {
  var d = vaxPipeData(apiUrl), page = Math.max(1, parseInt(d.page, 10) || 1);
  if (d.mode === "search") return parseSearchResponse(html, apiUrl);
  var chId = String(d.id || "1001").replace(/[^0-9]/g, "") || "1001";
  var rawHtml = String(html || "");
  var apiStr = String(apiUrl || "").split("|")[0];
  var urlMatchesChannel = (chId === "1001") ? (apiStr.indexOf("/channel/") < 0) : (apiStr.indexOf("/channel/" + chId) >= 0);
  if (page === 1 && urlMatchesChannel && rawHtml.length > 500 && !/^https?:\/\//i.test(rawHtml.trim())) {
    var rsc = parseWetvRSCChannelHTML(rawHtml, chId);
    if (rsc && isArray(rsc.modules) && rsc.modules.length) {
      var rscItems = dedupeCards(buildCardsFromModules(rsc.modules));
      var rscCards = [];
      for (var ri = 0; ri < rscItems.length; ri++) { var rc = vaxSharedCard(rscItems[ri]); if (rc) rscCards.push(rc); }
      if (rscCards.length) {
        return vaxJson({ items: rscCards, pagination: { currentPage: page, totalPages: (rsc.has_next_page && rsc.page_ctx) ? page + 1 : page } });
      }
    }
  }
  var x = fetchWetvList({ mode: "channel", id: chId }, page), cards = [];
  for (var i = 0; i < (x.items || []).length; i++) { var c = vaxSharedCard(x.items[i]); if (c) cards.push(c); }
  return vaxJson({ items: cards, pagination: { currentPage: page, totalPages: x.next ? page + 1 : page } });
}
function parseSearchResponse(html, apiUrl) {
  var d = vaxPipeData(apiUrl), key = String(d.key || ""), page = Math.max(1, parseInt(d.page, 10) || 1);
  var x = searchWetv(key, page); return vaxJson({ items: (x.items || []).map(function(a) { return { id: a.link, title: a.name, posterUrl: a.cover, backdropUrl: a.cover, description: a.description, lang: "Tiếng Việt", datasend: a.link }; }), pagination: { currentPage: page, totalPages: x.next ? page + 1 : page } });
}
function vaxEpisode(item, cid, i) {
  item = item || {};
  var vid = trimText(item.vid || item.video_id || item.id || "");
  if (!vid) return null;
  var number = Number(item.episode || item.man_episode || i + 1) || i + 1;
  var name = trimText(item.title || item.name || "");
  if (!name || isTrailerOrClip(item)) name = "Tập " + number;
  return { id: buildPlayUrl(cid, vid), slug: vid, name: name, thumb: normalizeImage(item.pic_1280_720 || item.pic_496_280 || item.pic || ""), datasend: vaxJson({ cid: cid, vid: vid }), ids: [{ name: "1080P", url: "", datasend: vaxJson({ cid: cid, vid: vid, defn: "fhd" }) }, { name: "720P", url: "", datasend: vaxJson({ cid: cid, vid: vid, defn: "shd" }) }, { name: "480P", url: "", datasend: vaxJson({ cid: cid, vid: vid, defn: "hd" }) }] };
}
function parseMovieDetail(html, apiUrl, datasend) {
  var d = vaxPipeData(apiUrl), ids = parseWetvInput(d.cid ? { cid: d.cid, vid: d.vid } : apiUrl);
  var raw = String(html || "").trim();
  var preJson = null;
  if (raw && raw.charAt(0) === "{") {
    var pj = safeJsonParse(raw);
    if (pj && (pj.data || pj.playData)) preJson = pj;
  }
  var p = fetchPlayData(ids.cid, ids.vid, preJson), c = p.coverInfo || {}, cid = c.cid || ids.cid, videos = p.videoList || [], eps = [];
  for (var i = 0; i < videos.length; i++) {
    if (isTrailerOrClip(videos[i])) continue;
    var e = vaxEpisode(videos[i], cid, i);
    if (e) eps.push(e);
  }
  if (!eps.length && ids.vid) { var one = vaxEpisode({ vid: ids.vid, title: c.title || "Phát video" }, cid, 0); if (one) eps.push(one); }
  return vaxJson({ id: cid, title: trimText(c.title || "WeTV"), originName: trimText(c.secondTitle || ""), posterUrl: normalizeImage(c.posterVt || c.posterHz || ""), backdropUrl: normalizeImage(c.pic_640_360 || c.posterHz || ""), description: trimText(c.description || ""), year: trimText(c.year || ""), rating: trimText(c.score || ""), status: trimText(c.updateInfo || ""), category: trimText(c.category || c.mainGenres || ""), director: trimText(c.director || ""), casts: trimText(c.actorNames || c.actors || ""), episode_current: trimText(c.episodeUpdated || c.episodeAll || ""), servers: [{ name: "WeTV", episodes: eps }] });
}
function parseDetailResponse(html, apiUrl, datasend) { return getStreamLink(apiUrl, datasend); }
function getStreamLink(episodeId, datasend) {
  var d = datasend || {}; if (typeof d === "string") d = safeJsonParse(d) || {};
  if (!d.cid || !d.vid) { var p = parseWetvInput(episodeId); d.cid = d.cid || p.cid; d.vid = d.vid || p.vid; }
   var info = fetchGetVinfo({ cid: d.cid, vid: d.vid, defn: d.defn || "", pageUrl: buildPlayUrl(d.cid, d.vid) });
   var vi = selectFullLengthVideo(info); if (!vi) throw new Error("WeTV không trả stream");
   var preview = Number(info.preview || 0), total = Number(vi.td || vi.duration || 0), state = Number(vi.st || 0), channel = Number(vi.ch || 0);
   if (state === 8 || channel === 2 || (preview > 0 && total > preview + 30)) {
     try { if (typeof toast === "function") toast("Tập VIP chỉ được xem thử " + Math.round((preview || 390) / 60) + " phút. Hãy đăng nhập tài khoản VIP WeTV."); } catch (e) {}
   }
   var url = selectPlayableMediaUrl(vi, buildPlayUrl(d.cid, d.vid)); if (!url) throw new Error("Không có URL HLS");
  var subs = buildWetvSubtitleTracks(info.sfl, buildPlayUrl(d.cid, d.vid)), headers = buildMediaHeaders(url, buildPlayUrl(d.cid, d.vid));
  return vaxJson({ url: url, mimeType: "application/x-mpegURL", isEmbed: false, headers: headers, subtitles: subs || [], skipTimes: [] });
}
/* Native fallback: WeTV hiện redirect 307 Next.js JSON cũ; API channel trả JSON trực tiếp. */
function parseWetvRSCChannelHTML(html, id) {
  var cards = [], seen = {};
  var raw = String(html || "");
  if (!raw) return null;
  // Unescape Next.js RSC flight payload strings ("\"cid\":\"...\"") as well as plain JSON
  var flat = raw.replace(/\\"/g, '"').replace(/\\\\/g, '\\');
  var re = /"cid":"([a-z0-9]{10,20})"[^}]{0,400}?"title":"([^"]+)"[^}]{0,500}?(?:"pic"|"imageUrl"|"imgVertical"|"imgHorizon"):"([^"]+)"/g;
  var m;
  while ((m = re.exec(flat))) {
    var cid = trimText(m[1]), title = trimText(m[2]), pic = trimText(m[3]);
    if (!cid || !title || seen[cid]) continue;
    seen[cid] = 1;
    cards.push({ cid: cid, id: cid, title: title, pic: pic });
    if (cards.length >= 48) break;
  }
  if (!cards.length) {
    var re2 = /href="\/vi\/play\/([a-z0-9]{10,20})"[^>]*>[\s\S]{0,600}?alt="([^"]+)"[\s\S]{0,400}?src="([^"]+)"/gi;
    while ((m = re2.exec(raw))) {
      var c2 = trimText(m[1]), t2 = trimText(m[2]), p2 = trimText(m[3]);
      if (!c2 || seen[c2]) continue;
      seen[c2] = 1;
      cards.push({ cid: c2, id: c2, title: t2 || "WeTV", pic: p2 });
      if (cards.length >= 48) break;
    }
  }
  return cards.length ? { modules: [{ items: cards }], has_next_page: false, page_ctx: "" } : null;
}

function wetvChannelRequest(id, pageCtx) {
  id = String(id || "1001").replace(/[^0-9]/g, "") || "1001";
  var refPath = id === "1001" ? "" : ("/channel/" + encodeURIComponent(id));
  if (!pageCtx) {
    var ssrUrls = id === "1001"
      ? [WETV_BASE + WETV_LANG_PATH]
      : [WETV_BASE + WETV_LANG_PATH + "/channel/" + encodeURIComponent(id) + "?id=" + encodeURIComponent(id), WETV_BASE + WETV_LANG_PATH];
    for (var s = 0; s < ssrUrls.length; s++) {
      try {
        var r2 = httpRequest(ssrUrls[s], { method: "GET", noCookie: true, timeout: 7000, headers: {
          "User-Agent": VAX_WETV_UA,
          "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
          "Referer": WETV_BASE + WETV_LANG_PATH
        }});
        if (r2 && r2.isSuccessful && r2.body) {
          var parsed = parseWetvRSCChannelHTML(r2.body, id);
          if (parsed) return parsed;
        }
      } catch (e2) {}
    }
  }
  var q = "id=" + encodeURIComponent(id);
  if (pageCtx) q += "&pageCtx=" + encodeURIComponent(String(pageCtx));
  var urls = [
    WETV_API_BASE + "/channel?" + q,
    WETV_API_BASE + "/channel?pageCtx=" + encodeURIComponent(String(pageCtx || "")) + "&id=" + encodeURIComponent(id)
  ];
  var last = null;
  for (var i = 0; i < urls.length; i++) {
    try {
      var r = httpRequest(urls[i], { method: "GET", noCookie: true, timeout: 7000, headers: {
        "User-Agent": VAX_WETV_UA,
        "Accept": "application/json, text/plain, */*",
        "Referer": WETV_BASE + WETV_LANG_PATH + refPath
      }});
      if (r && r.isSuccessful) {
        var body = String(r.body || "").replace(/^\s*[\w$.]+\(/, "").replace(/\);?\s*$/, "");
        var j = safeJsonParse(body);
        if (j) return j;
      }
      last = r && r.status;
    } catch (e) { last = e; }
  }
  throw new Error("WeTV API channel HTTP " + String(last || 404));
}
function fetchInitialChannelData(id) {
  var j = wetvChannelRequest(id, "");
  if (j && j.pageProps && j.pageProps.data) return j.pageProps.data;
  if (j && j.modules) return j;
  if (j && j.response) return j.response;
  throw new Error("WeTV không đọc được API channel");
}
function fetchApiChannelPage(id, pageCtx) {
  var j = wetvChannelRequest(id, pageCtx || "");
  if (j && j.response) return j.response;
  if (j && j.modules) return j;
  return { modules: [], has_next_page: false, page_ctx: "" };
}
function parseEmbedResponse() { return "{}"; }
function parseCategoriesResponse() { return "[]"; } function parseCountriesResponse() { return "[]"; } function parseYearsResponse() { return "[]"; }

