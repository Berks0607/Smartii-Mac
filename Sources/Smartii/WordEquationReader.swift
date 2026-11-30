import Foundation

// Preserve common Office Math structures rather than flattening every run.
final class WordEquationReader: NSObject, XMLParserDelegate {
    private final class Node {
        let name: String
        var text = ""
        var children: [Node] = []
        init(_ name: String) { self.name = name }
        func child(_ name: String) -> String {
            children.first { $0.name == name }?.render() ?? ""
        }
        func render() -> String {
            switch name {
            case "m:f": return "(" + child("m:num") + ")/(" + child("m:den") + ")"
            case "m:sSup": return "(" + child("m:e") + ")^(" + child("m:sup") + ")"
            case "m:sSub": return child("m:e") + "_(" + child("m:sub") + ")"
            case "m:sSubSup": return child("m:e") + "_(" + child("m:sub") + ")^(" + child("m:sup") + ")"
            case "m:rad":
                let degree = child("m:deg")
                return degree.isEmpty ? "√(" + child("m:e") + ")" : "root(" + degree + ")(" + child("m:e") + ")"
            case "m:t", "w:t": return text
            case "w:tab": return "\t"
            case "w:br": return "\n"
            case "w:p": return children.map { $0.render() }.joined() + "\n"
            case "w:tc": return children.map { $0.render() }.joined() + "\t"
            case "w:tr": return children.map { $0.render() }.joined() + "\n"
            case "m:oMath": return " " + children.map { $0.render() }.joined() + " "
            default:
                if name.hasSuffix("Pr") { return "" }
                return children.map { $0.render() }.joined()
            }
        }
    }
    private let root = Node("root")
    private var stack: [Node] = []
    static func read(_ data: Data) -> String? {
        let reader = WordEquationReader()
        reader.stack = [reader.root]
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        return parser.parse() ? reader.root.render() : nil
    }
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String : String] = [:]) {
        let node = Node(qName ?? elementName)
        stack.last?.children.append(node)
        stack.append(node)
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { stack.last?.text += string }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if stack.count > 1 { stack.removeLast() }
    }
}
