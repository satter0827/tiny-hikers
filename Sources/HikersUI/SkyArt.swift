import CoreGraphics
import Foundation

extension Motif {
    // Each row is separated by a slash. Outline the silhouette once at its native pixel scale.
    private var pixels: String {
        switch self {
        case .flake:
            ".s..w..s./..w.w.w../s..www..s/.ww.s.ww./..wswsw../.ww.s.ww./s..www..s/..w.w.w../.s..w..s."
        case .snow:
            "....w..s.....w/..s.......w.../......www...../..wwwwwwwss.../.wwwssswwwwwss/wwwwwwwwwwwsss/sswwwwsssssiii"
        case .snowman:
            "....rrr.../...rhrr.../..rrrrrr../...wwww.../..wkwkws../..wwoows../...wwww.../..rrrrrrr./.swwkwwsr./awwwwwwwsa/.swwkwwss./..ssssss.."
        case .thaw:
            "..www...w../.wwwwwwwws./wwwwssswwss/.s.i..is.i./.s.s..s..s./...s..s..../......s..s./...u......./..sws....u./...u......."
        case .bud: "...pp.../.phhhp../.hrrrh../..gld.../...g...l/ll.g..gg/.ggglgg./...a...."
        case .plum:
            "...hp.hhp.../..hpppphh.../..hpryrhp.../.hppyyypph../..hhrrrhh..a/...phphp..aa/....aa..aa../......aa...g/....aa..ggg./..aa........"
        case .blossom:
            "..wc.ww.../..wwwww.../.wwyoyww../.cwoyowc../..wwwww..g/..cw.wc.gg/...a..gg../....aa..../.....a...."
        case .whiteEye:
            "....gggg..../...lllllg.../..llwwwlg.../..llwkwlg.oo/ggllwwwllll./.gdgglcccy../..dgllccc.../....o.o...../..aaaaaaaa.."
        case .shoot: "......ll/ll...llg/llg.lgg./.gglg.../...g..../...g..../..aaa.../.aaaaa.."
        case .dandelion:
            "...y.y.../.yyyyyyy./..yooyy../.yyoyoyy./..ooooo../....g...l/ll..g.llg/.gg.g.gg./...ggg..."
        case .butterfly:
            "yy..k.k..yy/yoy.....yoy/yyoy.k.yoyy/.yooykyoooy/..yyokoyy../.oyo.k.oyo./..oy...yo../...o...o..."
        case .cherryBud:
            "...ph...../..ppph..ph/..hhph.pph/...gg..hh./...a..gg../.l..aa..../llg.a...../..gga...../...aa....."
        case .cherry:
            "..wp.wp..../..wwppw..../.wwpyppw.../.wpyyypw..p/..wpppw..ph/..pw.wp.aa./....aa.aa../......a..gg/....aa.llg."
        case .sakura:
            "....wp.wp..pp.../.pp.wwppw.ppph../.ppwwpyppwppyh../...wpyyypwhhh..a/..ppwpppw..a..aa/.phppw.wp.aa.aa./..pyph.aaaaaa.../..hhhpa..a...lg./....aa..aa.llg../......aaa......."
        case .petals:
            "pw........p./ppp..p...pp./.h...pw...../............/....wp.wp.../....wwppw.../...wwpyppw../...wpyyypw../.p..wpppw.../pp..pw.wp..."
        case .leaves:
            ".lg....pw./llg...ppph/.gg...hph./...a..a.../....aa..lg/....a.llgg/....agg.../...a......"
        case .sprout: ".......ll/lll...lll/lllg.llgg/.ggg.gg../...gg..../....g..../....d...."
        case .swallow:
            "k..........k/.bk.......bk/.bbk.....bk./..bbkk.kkb../....kbkbk.../.....wbro.../.....bkb..../....k..bk.../...k.....k.."
        case .clover: ".ll.ll../gglglgg./.gglgg../llgggll./glggglg./.gg.gg../....g.../.....g.."
        case .tree:
            ".....llg...../...llllggg.../..lllgllglg../.llggllggggg./.lgllglggdgg./ggglgggdggddd/.gggddggdddg./....aaa....../.....aa....../...ggggg....."
        case .drops:
            "..s.....s../..s.....s../.sws...sws./.sui...sui./..i.....i../.....s...../....sws..../....sui..../.....i....."
        case .hydrangea:
            "...vp..sw.../.pvpvvvvsi../vvwvvssvvvs./vpvpvswsvis./.vvvvisiiv../..viviivv.../lg..ig..llg./.llgggllgg../..gggggg..../.....g......"
        case .snail:
            "..........k.k/..aaaa......./.aooooa...gg./.aoyyaoa.gllg/.aoaaooa.gll./..aoooaaglg../..gaaaaglg.../ggllllllg...."
        case .rainbow:
            ".....rrrrr...../...rrooooorr.../..rooyyyyyoor../.royygggggyyor./.roygiiviiigyor/roygiv...vigyor/roygi.....igyor/wwww......wwwww/sssss....ssssss"
        case .morningGlory:
            "...vv..vv..../.vviivviivv../.viipwwpiiv../..vpwwwwpv.../..viipwpiiv../...vviiivv.../.....gg..gllg/..ll..g.gglg./.llggggggg.../....ggg......"
        case .chime:
            "....a..../....a..../..sssss../.swwuuss./swuuuuuus/suurruuus/surrrruus/.ssaaass./....y..../....a..../...wpp.../...ppw.../...rrr..."
        case .summerCloud:
            ".......ww....../......wwww...../.....wwwwww..../...wwwwwwwws.../..wwwwwwwwwws../.wwwwwwsswwwss./wwwwsssssssssss/.ssssssiiiiiss."
        case .sunflower:
            "...y.y.y.../.yoyyyoyoy./..yoaaaoy../yyyaaoaayyy/.oyaaaaayo./yyyaaaaayyy/..yoyyyoy../.yo.ygy.oy./.....g..lll/.ll..g.ggg./..ggggg...."
        case .sail:
            "......r.../.....wr.../....wwr.../...wwwr.w./..wwwwr.ww/.wwwwwr.ww/......r.../rroooooorr/.aaaaaa.../..sssssss."
        case .fireworks:
            "y.....p.....y/..r...p...r../...r.....r.../....y...y..../.....w.w...../u.u...y...u.u/.....w.w...../....y...y..../...r.....r.../..p...w...p../p.....y.....p"
        case .goldfish:
            ".....r......w/...rrro....ow/..rrwwor..row/.rwrrowrrroo./owkwroorrr.../.wrwoor..roo./..wwro....row/....rr.....ww"
        case .dragonfly:
            ".www.....www./.sssw...wsss./....ssrss..../...orrkro..../wwss..r..ssww/ss....r....ss/......o....../......r....../......r......"
        case .highCloud:
            "......www....ww/....wwwww..ww../...wwwwwwww..../.sssssss......./....ww......www/..ssssss..sss.."
        case .grass:
            "..cc.....cy/...yc..cyy./.c..y..cy../.yc..a.y.../..y..ay...g/...a.aa..gg/g..a.a..gg./.gg.aa.gg../...ggagg..."
        case .cricket:
            "a......a..../.a....a...../..kkkk...aa./..kykkaaak.a/...kkkkak..k/..a.kkka..a./.a..a..a..a."
        case .cosmos:
            "..ph.pp.../.phpppph../..ppyypp../.hpyooyph./..ppyypp../.phpppph../..hp.gp..l/.....g..lg/..ll.glgg./...ggg...."
        case .acorn:
            ".....a..../....a...../..aaaaaa../.ayayayaa./.aaaaaaaa./..oyoooo../..oyoooo../..ooooaa../...oaaa.../....a....."
        case .chestnut:
            ".....a...../....oa...../...ooooa.../..oyyoooa../.oyoooooaa./.oooooaaaa./.yyyyyoooo./..ooooaaa.."
        case .maple:
            ".....o...../..o..r..o../..ro.r.or../..rrrorrro./ororroorrro/.rrroorrrr./...ororoo../..rr.a.rr../.....a....."
        case .leaf:
            "......yyo/....yyyyo/...yyyooo/..yyyoyoo/.yyyooyoo/.oyoyyoo./.ooyooo../.oooo..../a........"
        case .ginkgo:
            "..yyyyyyyy../.yyyy.yyyyy./yyyyo.oyyyyy/yoyyo.oyyyyo/.oyyy.oyyyo./...oyyoyoo../.....oo...../......a...../......a....."
        case .crimson:
            ".....r...../..r..r..r../..hr.r.rh../..rrrrrrr../rhrrrorrrhr/.rrrroorrr./...rrarr.../..rr.a.rr../.....a....."
        case .falling:
            "..y.....rrr/..oy....oo./.....o...../....ry.ro../....orrro../...rrrorr../.....r.r.../..yy..a..../.oo........"
        case .wind:
            ".......www.../.........sw../..wwwwwwwws../............./wwwwwwwwwwwww/............/..sssssss..../.......ws..../.....www....."
        case .frost:
            "w..s..w..s..w/.w.s..s..s.w./..www.w.www../.....sss...../.wwwwwwwssww./....s.w.s..../...w..w..w..."
        case .pine:
            ".....d...../....ggg..../...ggggd.../....ggd..../..gggddgg../...ggggd.../.ggggdddgd./..ggggddd../gggggdddddd/....aaa...."
        case .lights:
            ".....y...../....gyg..../...grggg.../..ggggyyg../...ggsgg.../..ggyyggg../.gprgggwgg./..gggyggg../ggysggggrgg/....aaa...."
        case .crystal:
            ".s..s.s..s./..s..w..s../s.s..w..s.s/.ssw.w.wss./....www..../swwwswswwws/....www..../.ssw.w.wss./s.s..w..s.s/..s..w..s../.s..s.s..s."
        case .mochi:
            ".....gll.../....ooo..../....yoo..../...wwwww.../..wwwwwcc../...ccccc.../.wwwwwwwww./wwwwwwwwccc/.ccccccccc./rrrrryrrrrr/..aaayaaa.."
        case .mask:
            ".y.......y./.oo.rrr.oo./.rrrhrhrrr./rrrrrrrrrrr/rkkrrrrrkkr/rwykrrrkywr/rrrrooorrrr/.rwkkkwwrr./..rrrrrrr.."
        case .chocolate:
            ".rrr...rrr./rphrr.rrrrr/rhrrrrrrrrr/rrrrrrrrrrr/.rrryyyrrr./..rryryrr../...ryyyr.../....rrr..../.....r....."
        case .diamond:
            ".....p...../...ppppp.../.ppppppppp./.hhhhhhhhh./.wwwwwwwww./.ccccccccc./.lllllllll./.ggggggggg."
        case .candy: "p...www...p/pp.wrrrw.pp/phpwrwwrphp/phrwrwrrrhp/phpwrrrwphp/pp.wwww..pp/p.........p"
        case .carp:
            ".y............/.a..rrrrrrr..r/.a.rwwrrwrrr.r/.acrkwrwrrwrrr/.a.rwwrrwrrr.r/.a..rrrrrrr..r/.a............/.a..ssssss..s./.aaswkswswsis./.a..ssisiisss./.a............/.a............"
        case .carnation:
            "..rh.rhr.../.hrhhrhhr../rhhrhrrhrh./.rrhrrhrr../..hrrrrr.../...gggg..../.....g...ll/.ll..g..gg./..gg.ggg.../....gg....."
        case .rose:
            "..yyyyyy../.yoooyyoy./yoyyyoyyoy/yoyoyyyoyy/.yyoooyyo./..oyyyoo../...gggg.../.....g..ll/.ll..g.gg./..ggggg..."
        case .bamboo:
            "......g...ll./..ll..g.llg../..glg.ggg..p./.s..ggg...pp./.s...lg..lpp./....ggglgg.../..lgg.g..ll../.gg...g...y../.v....g...y../.v....g...y../......g......"
        case .peak:
            ".......rrrr.../.......arrrr../.......a....../......ww....../.....wwww...../....wwwwww..../...iwwiiwws.../..iisiiissss../.iiiiiiiissss./bbbbbbbbbbbiii"
        case .dumplings:
            ".....ww...../....wwwc..../...wwccww.../..wwwcwwwc../.wwccwwccww./wwwcwwwcwwwc/.aaaaaaaaaa./...yyyyyy.../....ayyaa..."
        case .pumpkin:
            ".....gg..../.....a...../..ooooooo../.oyyooyooo./ooookoookoo/ookkkokkkoo/ooooooooooo/ookokokokoo/.ookkkkkoo./..ooooooo.."
        case .longCandy:
            "..hh..rr../..ww..ww../..hh..rr../.wwwwwwww./.wrrwwrrw./.wwrrrrww./.wpwrrwpw./.wwwwwwww./.whwhwhhw./.wwwwwwww./.wrwwwwrw./.rrrrrrrr."
        case .cake:
            "....r...g.r../...yrr...rrr./...rrr..ryrr./..wwwwwwwwww./.wwppwwppwwww/.wwwwwwwwwwwc/.cyyyyyyyyyyc/.rrrrwwrrrrrc/.cyyyyyyyyyyc/.cccccccccccc"
        case .bean:
            "..cc./.cyyy/yyooy/.yoo."
        case .strawberry:
            ".g.glg../..lgg.../.rrrrrr./rryrryrr/rrrrrryr/.ryrrrr./..rryr../...rr..."
        case .noodles:
            "...c...c.../..c...c..../...c...c..a/....yyyaaa./..aayya....../..yoyyoyy../.yyygrygyy./wwwwwwwwwww/.rrrrrrrrr./..rrrrrrr../...aaaaa..."
        }
    }

    private static let palette: [Character: UInt32] = [
        "w": 0xfffaf1, "c": 0xffe5ad, "y": 0xffcf37, "o": 0xff852f,
        "r": 0xe93839, "p": 0xffbcca, "h": 0xe75b8a, "v": 0x9667d7,
        "s": 0x9be0ff, "u": 0x38cec6, "i": 0x4179c6, "b": 0x304180,
        "l": 0xbdda55, "g": 0x55ae56, "d": 0x187264, "a": 0x97492e, "k": 0x241631,
    ]
    private static let images = Dictionary(uniqueKeysWithValues: allCases.map { ($0, $0.image()) })

    var sprite: CGImage { Self.images[self]! }

    private func image() -> CGImage {
        let rows = pixels.split(separator: "/")
        let width = 2 + (rows.map(\.count).max() ?? 0), height = rows.count + 2
        var rgba = [UInt32](repeating: 0, count: width * height)
        for (y, line) in rows.enumerated() {
            for (x, key) in line.enumerated() where key != "." {
                let i = (y + 1) * width + x + 1
                for j in [i - 1, i + 1, i - width, i + width] where rgba[j] == 0 {
                    rgba[j] = UInt32(0x241631ff).bigEndian
                }
                rgba[i] = ((Self.palette[key]! << 8) | 255).bigEndian
            }
        }
        let bytes = rgba.withUnsafeBytes { Data($0) }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: CGDataProvider(data: bytes as CFData)!, decode: nil, shouldInterpolate: false,
            intent: .defaultIntent)!
    }
}

extension CGContext {
    func stamp(_ motif: Motif, at center: CGPoint, size: Double, alpha: Double = 1) {
        let image = motif.sprite
        let unit = max(1, (size / Double(max(image.width, image.height))).rounded(.down))
        let w = Double(image.width) * unit, h = Double(image.height) * unit
        saveGState()
        setAlpha(alpha)
        interpolationQuality = .none
        translateBy(x: (center.x - w / 2).rounded(), y: (center.y + h / 2).rounded())
        scaleBy(x: 1, y: -1)
        draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        restoreGState()
    }
}
