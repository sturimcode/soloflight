import Foundation

/// The files of the two models, and where to get them. Every address names one exact version, and the hashes are compared at the end. So nobody can put another file
/// in their place, not even whoever runs the server, and it doesn't matter which address a file comes from.
public struct Manifest: Sendable {
    public enum Model: Sendable { case speech, picking }

    package struct File: Sendable {
        /// Below the folder with the models.
        package let model: Model, path: String, size: Int64, sha256: String
        /// All of them have the same file. If the first one doesn't work, the next one gets a try.
        package let addresses: [URL]
        package init(model: Model, path: String, size: Int64, sha256: String, addresses: [URL]) { (self.model, self.path, self.size, self.sha256, self.addresses) = (model, path, size, sha256, addresses) }
    }

    /// In the order in which they are fetched.
    package let files: [File]
    package let size: Int64
    package init(_ files: [File]) { (self.files, size) = (files, files.reduce(0) { $0 + $1.size }) }

    /// Where the models live. The second program knows no other place.
    public static let home = URL.applicationSupportDirectory.appending(path: "Soloflight/Models")

    /// The speech model comes first, because it is the small one and people can already talk while the other is still on its way.
    public static let now = Manifest(
        list(.speech, "parakeet-tdt-0.6b-v3-coreml", from: ["https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v3-coreml/resolve/7dd20fe6b1797d35f5e3307e8b1732d9a178edfe"], [
            ("Decoder.mlmodelc/analytics/coremldata.bin", 243, "4238c4e81ecd0dc94bd7dfbb60f7e2cc824107c1ffe0387b8607b72833dba350"),
            ("Decoder.mlmodelc/coremldata.bin", 554, "18647af085d87bd8f3121c8a9b4d4564c1ede038dab63d295b4e745cf2d7fb99"),
            ("Decoder.mlmodelc/metadata.json", 3_427, "a39e93cd8371b8ded92635c7804fcd0590f0d1dd9415c6d19a0484be073077d9"),
            ("Decoder.mlmodelc/model.mil", 13_110, "ef2a0a281695398a62fde86ac269c68f73d5b578d7ed3b31f2ba91a2d1ea1f35"),
            ("Decoder.mlmodelc/weights/weight.bin", 23_604_992, "48adf0f0d47c406c8253d4f7fef967436a39da14f5a65e66d5a4b407be355d41"),
            ("Encoder.mlmodelc/analytics/coremldata.bin", 243, "42e638870d73f26b332918a3496ce36793fbb413a81cbd3d16ba01328637a105"),
            ("Encoder.mlmodelc/coremldata.bin", 485, "d48034a167a82e88fc3df64f60af963ab3983538271175b8319e7d5720a0fb86"),
            ("Encoder.mlmodelc/metadata.json", 2_921, "da24da9cca943fb29d7fa8e376d57fca7cb3aa08ca51b956b0b0e56813f087e9"),
            ("Encoder.mlmodelc/model.mil", 959_769, "ed7b19156ca29fa7dfd6891deb9fda4b0e8893f68597c985d135736546a43808"),
            ("Encoder.mlmodelc/weights/weight.bin", 445_187_200, "e2020f323703477a5b21d7c2d282c403e371afb5962e79877e3033e73ba6f421"),
            ("JointDecisionv3.mlmodelc/analytics/coremldata.bin", 243, "26def4bf73dd56d29dee21c8ef97cb8969e62f6120ed1adc91e46828e2737b6c"),
            ("JointDecisionv3.mlmodelc/coremldata.bin", 521, "f5fc08b741400f0088492c9e839418b1e18522f19cba28d361dd030c5f398342"),
            ("JointDecisionv3.mlmodelc/metadata.json", 3_453, "d9307211b9a37e0f0ac260c7660b1571a3de25841035cfdf9b58fd40425f890f"),
            ("JointDecisionv3.mlmodelc/model.mil", 11_775, "be60732943389a047175111a83f8839f3eb39d4803adafa828a0871b2f39818d"),
            ("JointDecisionv3.mlmodelc/weights/weight.bin", 12_642_764, "4e0e63d840032f7f07ddb1d64446051166281e5491bf22da8a945c41f6eedb3e"),
            ("Preprocessor.mlmodelc/analytics/coremldata.bin", 243, "c9beeb989c8d66f8be11df59bc6df277ec76cee404f6865b46243835ef562f6d"),
            ("Preprocessor.mlmodelc/coremldata.bin", 486, "dbde3f2300842c1fd51ef3ff948a0bcffe65ffd2dca10707f2509f32c1d65b1d"),
            ("Preprocessor.mlmodelc/metadata.json", 2_841, "2a98699e22d279dd37fa1d238aeb1c6db1df0d6fad687775324157689d8f3acf"),
            ("Preprocessor.mlmodelc/model.mil", 28_181, "4b8518a956450fec57f06c2a21bdffc26973f7f1fa6842fb38fe917f896b6b93"),
            ("Preprocessor.mlmodelc/weights/weight.bin", 491_072, "129b76e3aeafa8afa3ea76d995b964b145fe83700d579f6ff42c4c38fa0968ea"),
            ("parakeet_vocab.json", 151_122, "7ec60e05f1b24480736ec0eed40900f4626bce1fa9a60fd700ec7e2a59198735"),
        ]) + list(.picking, "qwen3.5-4b", from: ["https://huggingface.co/unsloth/Qwen3.5-4B-GGUF/resolve/e87f176479d0855a907a41277aca2f8ee7a09523"], [
            ("Qwen3.5-4B-Q4_K_M.gguf", 2_740_937_888, "00fe7986ff5f6b463e62455821146049db6f9313603938a70800d1fb69ef11a4"),
        ]))

    private static func list(_ model: Model, _ folder: String, from places: [String], _ files: [(name: String, size: Int64, sha256: String)]) -> [File] {
        files.map { file in File(model: model, path: "\(folder)/\(file.name)", size: file.size, sha256: file.sha256, addresses: places.map { URL(string: "\($0)/\(file.name)")! }) }
    }
}
