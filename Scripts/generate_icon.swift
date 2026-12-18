import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
let size=1024
let space=CGColorSpace(name:CGColorSpace.sRGB)!
let c=CGContext(data:nil,width:size,height:size,bitsPerComponent:8,bytesPerRow:size*4,space:space,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
func rgb(_ r:CGFloat,_ g:CGFloat,_ b:CGFloat)->CGColor{CGColor(red:r,green:g,blue:b,alpha:1)}
let gradient=CGGradient(colorsSpace:space,colors:[rgb(0.70,0.64,0.94),rgb(0.39,0.28,0.72)] as CFArray,locations:[0,1])!
c.drawLinearGradient(gradient,start:CGPoint(x:0,y:1024),end:CGPoint(x:1024,y:0),options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
c.translateBy(x:0,y:1024);c.scaleBy(x:1,y:-1)
c.scaleBy(x:1024/120.0,y:1024/120.0)
let book=CGMutablePath();book.move(to:CGPoint(x:60,y:37));book.addQuadCurve(to:CGPoint(x:25,y:33),control:CGPoint(x:43,y:25));book.addLine(to:CGPoint(x:25,y:83));book.addQuadCurve(to:CGPoint(x:60,y:87),control:CGPoint(x:43,y:75));book.addQuadCurve(to:CGPoint(x:95,y:83),control:CGPoint(x:77,y:75));book.addLine(to:CGPoint(x:95,y:33));book.addQuadCurve(to:CGPoint(x:60,y:37),control:CGPoint(x:77,y:25));book.closeSubpath()
c.addPath(book);c.setFillColor(rgb(1,1,1));c.fillPath()
func line(_ pts:[CGPoint],_ color:CGColor,_ width:CGFloat){c.setStrokeColor(color);c.setLineWidth(width);c.setLineCap(.round);c.setLineJoin(.round);c.beginPath();c.addLines(between:pts);c.strokePath()}
line([CGPoint(x:60,y:39),CGPoint(x:60,y:84)],rgb(0.78,0.73,0.91),2.5)
for y in [44.0,54.0,64.0]{line([CGPoint(x:35,y:y),CGPoint(x:49,y:y)],rgb(0.61,0.53,0.85),3.5)}
line([CGPoint(x:70,y:52),CGPoint(x:77,y:59),CGPoint(x:88,y:45)],rgb(0.47,0.38,0.79),5)
line([CGPoint(x:70,y:69),CGPoint(x:85,y:69)],rgb(0.61,0.53,0.85),3.5)
let url=URL(fileURLWithPath:"AppAssets.xcassets/AppIcon.appiconset/AppIcon.png")
let dest=CGImageDestinationCreateWithURL(url as CFURL,UTType.png.identifier as CFString,1,nil)!
CGImageDestinationAddImage(dest,c.makeImage()!,nil);precondition(CGImageDestinationFinalize(dest))
