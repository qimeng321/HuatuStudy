import UIKit
enum ReportPDF {
    static func write(_ body:String,items:[Obj],images:[String:String],to url:URL)throws{
        let rect=CGRect(x:0,y:0,width:595,height:842)
        let renderer=UIGraphicsPDFRenderer(bounds:rect)
        try renderer.writePDF(to:url){ctx in
            ctx.beginPage();var y:CGFloat=40
            let attr:[NSAttributedString.Key:Any]=[.font:UIFont.systemFont(ofSize:11),.foregroundColor:UIColor.black]
            for line in body.components(separatedBy:"\n"){
                let str=line as NSString
                // Split long paragraphs before measuring to avoid clipping at page boundaries.
                let chunks=str.length==0 ? [""] : stride(from:0,to:str.length,by:220).map{str.substring(with:NSRange(location:$0,length:min(220,str.length-$0)))}
                for text in chunks {
                    let h=max(15,(text as NSString).boundingRect(with:CGSize(width:515,height:5000),options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:attr,context:nil).height+5)
                    if y+h>802{ctx.beginPage();y=40}
                    (text as NSString).draw(with:CGRect(x:40,y:y,width:515,height:h),options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:attr,context:nil);y+=h
                }
            }
            // Append captured images with their original question number and ID.
            for item in items{
                let urls=Extraction.imageURLs(item["question"] ?? [:])
                for u in urls{
                    guard let raw=images[Extraction.imageKey(u)],let data=Data(base64Encoded:raw),let img=UIImage(data:data),img.size.width>0,img.size.height>0 else{continue}
                    let scale=min(515/img.size.width,680/img.size.height,1)
                    let h=img.size.height*scale
                    if y+h+35>802{ctx.beginPage();y=40}
                    let title="题目 \(Extraction.value(item["number"])) · ID \(Extraction.value(item["questionId"]))"
                    (title as NSString).draw(at:CGPoint(x:40,y:y),withAttributes:attr);y+=25
                    img.draw(in:CGRect(x:40,y:y,width:img.size.width*scale,height:h));y+=h+15
                }
            }
        }
    }
}
