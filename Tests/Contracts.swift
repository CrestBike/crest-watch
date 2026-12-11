import Foundation

@main
struct ContractChecks {
    static func main() throws {
        precondition(Endpoint.parse(" 192.168.1.9:8765/ ")?.absoluteString == "http://192.168.1.9:8765")
        precondition(Endpoint.parse("http://crest-pc.local:80")?.absoluteString == "http://crest-pc.local")
        for invalid in ["https://crest-pc.local", "http://john@host", "http://host/path", "http://host:0", "http://host?q=1"] {
            precondition(Endpoint.parse(invalid) == nil)
        }
        let qrHash = Endpoint.parsePairing("http://crest-pc.local:8765/pair#code=4821")
        precondition(qrHash?.origin.absoluteString == "http://crest-pc.local:8765" && qrHash?.code == "4821")
        let qrQuery = Endpoint.parsePairing("http://192.168.1.9:8765/pair?code=0099")
        precondition(qrQuery?.origin.absoluteString == "http://192.168.1.9:8765" && qrQuery?.code == "0099")
        precondition(Endpoint.parsePairing("http://192.168.1.9:8765/")?.code == nil)
        precondition(Endpoint.parsePairing("https://evil.example/pair#code=1234") == nil)
        let expected = [111, 151, 181, 211, 241, 302]
        for (i, boundary) in expected.enumerated() {
            precondition(Zones.index(watts: Double(boundary), ftp: 201) == i)
            precondition(Zones.index(watts: Double(boundary + 1), ftp: 201) == i + 1)
        }
        precondition(Zones.index(watts: nil, ftp: 201) == nil)
        let json = """
        {"live":{"power":194.7,"powerFresh":true,"heartRate":null,"heartFresh":false,"cadence":82.5},
         "recording":{"sessionId":"ride"},"profileRevision":3,
         "workout":{"state":"running","mode":"erg","duration":900,"stage":2,"stageName":"恢复",
         "stageDuration":120,"stageElapsed":27,"riderTarget":170,"target":165,"biasPct":100,"freeWatts":160}}
        """
        let sample = try JSONDecoder().decode(Sensors.self, from: Data(json.utf8))
        precondition(sample.workout.structured && !sample.workout.freeERG && sample.workout.remaining == 93)
        let free = json.replacingOccurrences(of: "\"duration\":900", with: "\"duration\":0")
        let unlimited = try JSONDecoder().decode(Sensors.self, from: Data(free.utf8)).workout
        precondition(unlimited.freeERG && !unlimited.structured && unlimited.remaining == nil)
        let encoded = try JSONEncoder().encode(Command(action: "adjust_target", delta_watts: -15))
        let payload = try JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        precondition(payload?["delta_watts"] as? Int == -15 && payload?["delta_pct"] == nil)
        print("Endpoint, zone boundaries, workout and command checks passed")
    }
}
