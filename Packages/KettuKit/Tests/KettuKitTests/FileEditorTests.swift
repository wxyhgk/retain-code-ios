import Foundation
import Testing

@testable import KettuKit

@Suite struct FileEditorTests {
  private static func editor(_ decl: FileEditorDecl) -> FileEditor {
    FileEditor(pluginId: "p", pluginTitle: "P", revision: 0, decl: decl)
  }

  @Test func picksTheEditorOfAFile() {
    let structure = Self.editor(
      FileEditorDecl(id: "structure", extensions: [".xyz", ".gjf"], content: .bytes))
    let input = Self.editor(
      FileEditorDecl(id: "input", extensions: [".gjf"], isDefault: true, contains: ["#"]))
    let test = Self.editor(FileEditorDecl(id: "test", extensions: [".test.gjf"], isDefault: true))
    let all = [structure, input, test]
    #expect(FileEditors.needsHead(all, path: "a/B.GJF"))
    #expect(!FileEditors.needsHead(all, path: "a/b.xyz"))
    #expect(FileEditors.matching(all, path: "a/B.GJF", head: "# opt") == [structure, input])
    #expect(FileEditors.matching(all, path: "a/b.gjf", head: nil) == [structure])
    #expect(FileEditors.matching(all, path: "a/b.test.gjf", head: "# opt") == [test, structure, input])
    #expect(FileEditors.matching(all, path: ".gjf", head: "#").isEmpty)
    let two = [structure, input]
    #expect(FileEditors.chosen(two, choice: nil) == input)
    #expect(FileEditors.chosen(two, choice: structure.id) == structure)
    #expect(FileEditors.chosen(two, choice: "plugin:gone/x") == input)
    #expect(FileEditors.chosen(two, choice: FileEditors.none) == nil)
    #expect(FileEditors.typeKey("a/B.GJF") == ".gjf")
    #expect(FileEditors.typeKey("Makefile") == "makefile")
  }

  @Test func readsDeclarationsAndLeavesOutUnknownOnes() throws {
    let json = """
      {"name":"chem","editors":[
        {"id":"structure","title":{"en":"Structure","zh-CN":"分子结构"},"extensions":[".xyz"],"filenames":[],
         "entry":"a.html","priority":"default","content":"bytes"},
        {"id":"later","extensions":[".xyz"],"content":"stream"}]}
      """
    let contents = try JSONDecoder().decode(PluginContents.self, from: Data(json.utf8))
    #expect(contents.editors.map(\.id) == ["structure"])
    #expect(contents.editors.first?.isDefault == true)
    #expect(try JSONDecoder().decode(PluginContents.self, from: Data(#"{"name":"old"}"#.utf8)).editors.isEmpty)
  }

  @Test func putsThePolicyBeforeAnythingOfThePage() throws {
    for html in [
      "<!doctype html><html><head><script>go()</script></head><body></body></html>", "<script>go()</script>",
      "<!-- <head> --><!doctype html><head><script>go()</script></head>",
    ] {
      let page = FileEditors.document(html: html, css: ":root{}", dark: true)
      let policy = try #require(page.range(of: "Content-Security-Policy"))
      let own = try #require(page.range(of: "go()"))
      #expect(policy.lowerBound < own.lowerBound)
      #expect(page.hasPrefix("<!doctype html><html><head>"))
    }
  }

  @Test func takesOnlyTheMessagesAPageMaySend() {
    #expect(FileEditors.Message(["type": "ready"]) == .ready)
    #expect(FileEditors.Message(["type": "change", "text": "a"]) == .change("a"))
    #expect(FileEditors.Message(["type": "change"]) == nil)
    #expect(FileEditors.Message(["type": "save"]) == nil)
    #expect(FileEditors.Message("ready") == nil)
  }
}
