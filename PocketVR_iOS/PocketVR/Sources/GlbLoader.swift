import Foundation
import SceneKit
import UIKit

/// Native Swift glTF 2.0 / binary `.GLB` loader for SceneKit (`SCNNode` hierarchy + materials + textures).
enum GlbLoader {
    static func loadNode(archive: NvrArchive, path: String, targetSize: Float = 0, center: Bool = false, ground: Bool = false) -> SCNNode? {
        guard let raw = archive.readData(path: path), raw.count >= 12 else { return nil }
        let jsonDict: [String: Any]
        var binChunk: Data?

        let magic = raw.readLE32(0)
        if magic == 0x46546C67 { // "glTF"
            var offset = 12
            var jsonData: Data?
            while offset + 8 <= raw.count {
                let len = Int(raw.readLE32(offset))
                let typ = raw.readLE32(offset + 4)
                offset += 8
                guard len >= 0, offset + len <= raw.count else { break }
                let slice = raw.subdata(in: offset..<(offset + len))
                if typ == 0x4E4F534A && jsonData == nil { jsonData = slice }
                else if typ == 0x004E4942 && binChunk == nil { binChunk = slice }
                offset += len
            }
            guard let jd = jsonData,
                  let obj = (try? JSONSerialization.jsonObject(with: jd)) as? [String: Any] else { return nil }
            jsonDict = obj
        } else {
            guard let obj = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any] else { return nil }
            jsonDict = obj
        }

        let buffers = loadBuffers(json: jsonDict, binChunk: binChunk, archive: archive, basePath: path)
        let bufferViews = jsonDict["bufferViews"] as? [[String: Any]] ?? []
        let accessors = jsonDict["accessors"] as? [[String: Any]] ?? []
        let materials = jsonDict["materials"] as? [[String: Any]] ?? []
        let textures = jsonDict["textures"] as? [[String: Any]] ?? []
        let images = jsonDict["images"] as? [[String: Any]] ?? []
        let meshes = jsonDict["meshes"] as? [[String: Any]] ?? []
        let nodes = jsonDict["nodes"] as? [[String: Any]] ?? []

        // Decode embedded textures once
        var loadedImages: [UIImage?] = Array(repeating: nil, count: images.count)
        for (i, img) in images.enumerated() {
            if let bvIdx = img["bufferView"] as? Int, bvIdx < bufferViews.count,
               let slice = sliceBufferView(bufferViews[bvIdx], buffers: buffers) {
                loadedImages[i] = UIImage(data: slice)
            } else if let uri = img["uri"] as? String {
                if uri.hasPrefix("data:"), let comma = uri.firstIndex(of: ",") {
                    let b64 = String(uri[uri.index(after: comma)...])
                    if let d = Data(base64Encoded: b64) { loadedImages[i] = UIImage(data: d) }
                } else {
                    let rel = resolveRel(basePath: path, uri: uri)
                    if let d = archive.readData(path: rel) { loadedImages[i] = UIImage(data: d) }
                }
            }
        }

        func buildScnMaterial(_ matIdx: Int) -> SCNMaterial {
            let m = SCNMaterial()
            m.lightingModel = .physicallyBased
            m.diffuse.contents = UIColor.white
            guard matIdx >= 0, matIdx < materials.count else { return m }
            let matObj = materials[matIdx]
            let pbr = matObj["pbrMetallicRoughness"] as? [String: Any]
            if let bcf = pbr?["baseColorFactor"] as? [Double], bcf.count >= 4 {
                m.diffuse.contents = UIColor(
                    red: CGFloat(bcf[0]), green: CGFloat(bcf[1]),
                    blue: CGFloat(bcf[2]), alpha: CGFloat(bcf[3])
                )
            }
            if let texInfo = pbr?["baseColorTexture"] as? [String: Any],
               let texIdx = texInfo["index"] as? Int, texIdx < textures.count,
               let srcIdx = textures[texIdx]["source"] as? Int, srcIdx < loadedImages.count,
               let img = loadedImages[srcIdx] {
                m.diffuse.contents = img
                m.diffuse.wrapS = .repeat
                m.diffuse.wrapT = .repeat
            }
            m.isDoubleSided = (matObj["doubleSided"] as? Bool) ?? false
            return m
        }

        func buildMeshNode(_ meshIdx: Int) -> SCNNode? {
            guard meshIdx >= 0, meshIdx < meshes.count else { return nil }
            let prims = meshes[meshIdx]["primitives"] as? [[String: Any]] ?? []
            let holder = SCNNode()
            for prim in prims {
                guard let attrs = prim["attributes"] as? [String: Any],
                      let posIdx = attrs["POSITION"] as? Int, posIdx < accessors.count,
                      let posArr = readFloats(accessors[posIdx], bufferViews: bufferViews, buffers: buffers, comp: 3),
                      !posArr.isEmpty else { continue }

                let vertCount = posArr.count / 3
                let normArr: [Float]? = (attrs["NORMAL"] as? Int).flatMap {
                    $0 < accessors.count ? readFloats(accessors[$0], bufferViews: bufferViews, buffers: buffers, comp: 3) : nil
                }
                let uvArr: [Float]? = (attrs["TEXCOORD_0"] as? Int).flatMap {
                    $0 < accessors.count ? readFloats(accessors[$0], bufferViews: bufferViews, buffers: buffers, comp: 2) : nil
                }

                let indices: [Int32]
                if let indIdx = prim["indices"] as? Int, indIdx < accessors.count {
                    indices = readIndices(accessors[indIdx], bufferViews: bufferViews, buffers: buffers)
                } else {
                    indices = Array(0..<Int32(vertCount))
                }
                guard indices.count >= 3 else { continue }

                var sources: [SCNGeometrySource] = []
                let vVecs = (0..<vertCount).map { SCNVector3(posArr[$0*3], posArr[$0*3+1], posArr[$0*3+2]) }
                sources.append(SCNGeometrySource(vertices: vVecs))

                if let na = normArr, na.count >= vertCount * 3 {
                    let nVecs = (0..<vertCount).map { SCNVector3(na[$0*3], na[$0*3+1], na[$0*3+2]) }
                    sources.append(SCNGeometrySource(normals: nVecs))
                }
                if let ua = uvArr, ua.count >= vertCount * 2 {
                    let uvPts = (0..<vertCount).map { CGPoint(x: CGFloat(ua[$0*2]), y: CGFloat(ua[$0*2+1])) }
                    sources.append(SCNGeometrySource(textureCoordinates: uvPts))
                }

                let elem = SCNGeometryElement(indices: indices, primitiveType: .triangles)
                let geom = SCNGeometry(sources: sources, elements: [elem])
                let matIdx = (prim["material"] as? Int) ?? -1
                geom.materials = [buildScnMaterial(matIdx)]
                holder.addChildNode(SCNNode(geometry: geom))
            }
            return holder.childNodes.isEmpty ? nil : holder
        }

        let root = SCNNode()
        func visitNode(_ nodeIdx: Int, parent: SCNNode, depth: Int) {
            guard nodeIdx >= 0, nodeIdx < nodes.count, depth < 32 else { return }
            let nd = nodes[nodeIdx]
            let nNode = SCNNode()
            nNode.name = nd["name"] as? String
            if let tr = nd["translation"] as? [Double], tr.count >= 3 {
                nNode.simdPosition = SIMD3<Float>(Float(tr[0]), Float(tr[1]), Float(tr[2]))
            }
            if let rq = nd["rotation"] as? [Double], rq.count >= 4 {
                nNode.simdOrientation = simd_quatf(ix: Float(rq[0]), iy: Float(rq[1]), iz: Float(rq[2]), r: Float(rq[3]))
            }
            if let sc = nd["scale"] as? [Double], sc.count >= 3 {
                nNode.simdScale = SIMD3<Float>(Float(sc[0]), Float(sc[1]), Float(sc[2]))
            }
            if let mIdx = nd["mesh"] as? Int, let mn = buildMeshNode(mIdx) {
                nNode.addChildNode(mn)
            }
            parent.addChildNode(nNode)
            for ch in (nd["children"] as? [Int] ?? []) {
                visitNode(ch, parent: nNode, depth: depth + 1)
            }
        }

        let scenes = jsonDict["scenes"] as? [[String: Any]] ?? []
        let scIdx = min(max(0, (jsonDict["scene"] as? Int) ?? 0), max(0, scenes.count - 1))
        let rootIndices = (!scenes.isEmpty ? (scenes[scIdx]["nodes"] as? [Int]) : nil) ?? []
        if !rootIndices.isEmpty {
            rootIndices.forEach { visitNode($0, parent: root, depth: 0) }
        } else {
            for mi in 0..<meshes.count {
                if let mn = buildMeshNode(mi) { root.addChildNode(mn) }
            }
        }

        let (minB, maxB) = root.boundingBox
        let w = max(Float(maxB.x - minB.x), 1e-4)
        let h = max(Float(maxB.y - minB.y), 1e-4)
        let d = max(Float(maxB.z - minB.z), 1e-4)
        let normScale = (targetSize > 0) ? (targetSize / max(w, max(h, d))) : 1.0
        let container = SCNNode()
        if center || ground {
            let ox = center ? -Float(minB.x + maxB.x) * 0.5 * normScale : 0
            let oz = center ? -Float(minB.z + maxB.z) * 0.5 * normScale : 0
            let oy = ground ? -Float(minB.y) * normScale : (center ? -Float(minB.y + maxB.y) * 0.5 * normScale : 0)
            root.simdPosition = SIMD3<Float>(ox, oy, oz)
        }
        root.simdScale = SIMD3<Float>(repeating: normScale)
        container.addChildNode(root)
        return container
    }

    private static func loadBuffers(json: [String: Any], binChunk: Data?, archive: NvrArchive, basePath: String) -> [Data?] {
        let arr = json["buffers"] as? [[String: Any]] ?? []
        return arr.enumerated().map { idx, b in
            if let uri = b["uri"] as? String {
                if uri.hasPrefix("data:"), let comma = uri.firstIndex(of: ",") {
                    return Data(base64Encoded: String(uri[uri.index(after: comma)...]))
                }
                return archive.readData(path: resolveRel(basePath: basePath, uri: uri))
            }
            return idx == 0 ? binChunk : nil
        }
    }

    private static func resolveRel(basePath: String, uri: String) -> String {
        let dir = (basePath as NSString).deletingLastPathComponent
        return dir.isEmpty ? uri : "\(dir)/\(uri)"
    }

    private static func sliceBufferView(_ bv: [String: Any], buffers: [Data?]) -> Data? {
        let bufIdx = (bv["buffer"] as? Int) ?? 0
        guard bufIdx < buffers.count, let buf = buffers[bufIdx] else { return nil }
        let off = (bv["byteOffset"] as? Int) ?? 0
        let len = (bv["byteLength"] as? Int) ?? 0
        guard off >= 0, off + len <= buf.count else { return nil }
        return buf.subdata(in: off..<(off + len))
    }

    private static func readFloats(_ acc: [String: Any], bufferViews: [[String: Any]], buffers: [Data?], comp: Int) -> [Float]? {
        guard let bvIdx = acc["bufferView"] as? Int, bvIdx < bufferViews.count,
              let count = acc["count"] as? Int, count > 0 else { return nil }
        let bv = bufferViews[bvIdx]
        let bufIdx = (bv["buffer"] as? Int) ?? 0
        guard bufIdx < buffers.count, let buf = buffers[bufIdx] else { return nil }
        let typeStr = (acc["type"] as? String) ?? "SCALAR"
        let accComp = typeStr == "VEC2" ? 2 : (typeStr == "VEC3" ? 3 : (typeStr == "VEC4" ? 4 : 1))
        let baseOff = ((bv["byteOffset"] as? Int) ?? 0) + ((acc["byteOffset"] as? Int) ?? 0)
        let stride = max((bv["byteStride"] as? Int) ?? (accComp * 4), accComp * 4)
        var out = [Float](repeating: 0, count: count * comp)
        for i in 0..<count {
            let row = baseOff + i * stride
            guard row + comp * 4 <= buf.count else { break }
            for c in 0..<min(comp, accComp) {
                out[i * comp + c] = Float(bitPattern: buf.readLE32(row + c * 4))
            }
        }
        return out
    }

    private static func readIndices(_ acc: [String: Any], bufferViews: [[String: Any]], buffers: [Data?]) -> [Int32] {
        guard let bvIdx = acc["bufferView"] as? Int, bvIdx < bufferViews.count,
              let count = acc["count"] as? Int, count > 0 else { return [] }
        let bv = bufferViews[bvIdx]
        let bufIdx = (bv["buffer"] as? Int) ?? 0
        guard bufIdx < buffers.count, let buf = buffers[bufIdx] else { return [] }
        let compType = (acc["componentType"] as? Int) ?? 5123
        let cSize = compType == 5121 ? 1 : (compType == 5125 ? 4 : 2)
        let baseOff = ((bv["byteOffset"] as? Int) ?? 0) + ((acc["byteOffset"] as? Int) ?? 0)
        let stride = max((bv["byteStride"] as? Int) ?? cSize, cSize)
        var out = [Int32](repeating: 0, count: count)
        for i in 0..<count {
            let p = baseOff + i * stride
            guard p + cSize <= buf.count else { break }
            if compType == 5121 { out[i] = Int32(buf[p]) }
            else if compType == 5125 { out[i] = Int32(bitPattern: buf.readLE32(p)) }
            else { out[i] = Int32(buf[p]) | (Int32(buf[p + 1]) << 8) }
        }
        return out
    }
}

private extension Data {
    func readLE32(_ offset: Int) -> UInt32 {
        UInt32(self[offset])
            | (UInt32(self[offset + 1]) << 8)
            | (UInt32(self[offset + 2]) << 16)
            | (UInt32(self[offset + 3]) << 24)
    }
}
