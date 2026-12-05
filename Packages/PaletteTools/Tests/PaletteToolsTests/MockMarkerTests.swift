import Testing
@testable import PaletteTools

@Suite struct MockMarkerTests {
    @Test func parsesBareAndParameterizedMarkers() {
        #expect(MockMarker.parse("$uuid") == .uuid)
        #expect(MockMarker.parse("  $UUID ") == .uuid)
        #expect(MockMarker.parse("$datetime") == .dateTime)
        #expect(MockMarker.parse("$int") == .int(min: 0, max: 1000))
        #expect(MockMarker.parse("$int( 2 , 5 )") == .int(min: 2, max: 5))
        #expect(MockMarker.parse("$int(5,2)") == .int(min: 2, max: 5))
        #expect(MockMarker.parse("$int(-5,-1)") == .int(min: -5, max: -1))
        #expect(MockMarker.parse("$string") == .string(length: 12))
        #expect(MockMarker.parse("$string(1000)") == .string(length: 1000))
        #expect(MockMarker.parse("$date") == .date)
        #expect(MockMarker.parse("$time") == .time)
        #expect(MockMarker.parse("$pesel") == .pesel(.init()))
        #expect(MockMarker.parse("$nip") == .nip)
        #expect(MockMarker.parse("$regon") == .regon(long: false))
        // A PESEL birth date: year first or day first, with - or .
        let born = MockMarker.pesel(.init(birth: .date(year: 1990, month: 5, day: 12)))
        for date in ["1990-05-12", "12-05-1990", "1990.05.12", "12.05.1990"] {
            #expect(MockMarker.parse("$pesel \(date)") == born, "\(date)")
        }
        for date in ["1990.05-12", "12-05-90", "90-05-12", "12.05", "1990.13.01", "31.02.1990"] {
            #expect(MockMarker.parse("$pesel \(date)") == nil, "\(date)")
        }
        #expect(MockMarker.parse("$regon 14") == .regon(long: true))
        #expect(MockMarker.parse("$regon(14)") == .regon(long: true))
        #expect(MockMarker.parse("$regon 9") == .regon(long: false))
    }

    @Test func rejectsInvalidMarkers() {
        for text in ["uuid", "$", "$ uuid", "$uuidx", "$int(a)", "$int(1)", "$int(1,2,3)", "$int(1,2",
                     "$string(0)", "$string(-1)", "$string(1001)", "$string(abc)", "$uuid(1)",
                     "$int(99999999999999999999,1)", "$regon 10", "$regon(9,14)", "$nip 14"] {
            #expect(MockMarker.parse(text) == nil, "\(text)")
        }
    }

    @Test func displayIsCanonical() {
        #expect(MockMarker.int(min: 2, max: 5).display == "$int(2,5)")
        #expect(MockMarker.string(length: 12).display == "$string(12)")
        #expect(MockMarker.dateTime.display == "$dateTime")
        #expect(MockMarker.regon(long: false).display == "$regon")
        #expect(MockMarker.regon(long: true).display == "$regon(14)")
        #expect(MockMarker.named("PESEL") == .pesel(.init()))
        #expect(MockMarker.named("dateTime") == .dateTime)
        #expect(MockMarker.named("$uuid") == nil)
        #expect(MockMarker.named("nope") == nil)
    }

    @Test func namesAreInListOrderAndRoundTrip() {
        #expect(MockMarker.names == ["uuid", "int", "string", "date", "time", "dateTime", "pesel", "nip", "regon"])
        for name in MockMarker.names {
            let marker = MockMarker.named(name)
            #expect(marker != nil, "\(name)")
            if let marker {
                #expect(MockMarker.parse(marker.display) == marker, "\(name)")
            }
        }
    }

    @Test func parsesPeselOptions() {
        #expect(MockMarker.parse("$pesel(30)") == .pesel(.init(birth: .age(30...30))))
        #expect(MockMarker.parse("$pesel(30-20,K)") == .pesel(.init(birth: .age(20...30), sex: .female)))
        #expect(MockMarker.parse("$pesel(m, 1990-05-12)")
            == .pesel(.init(birth: .date(year: 1990, month: 5, day: 12), sex: .male)))
        #expect(MockMarker.parse("$pesel 30 m") == .pesel(.init(birth: .age(30...30), sex: .male)))
        #expect(MockMarker.parse("$pesel 30, m") == MockMarker.parse("$pesel(30,m)"))
        #expect(MockMarker.parse("$pesel(25-25)") == .pesel(.init(birth: .age(25...25))))
        #expect(MockMarker.parse("$pesel ") == .pesel(.init()))
        #expect(MockMarker.parse("$pesel(0)") != nil && MockMarker.parse("$pesel(150)") != nil)
        #expect(MockMarker.parse("$pesel(2000-02-29)") != nil)
    }

    @Test func rejectsBadPeselOptions() {
        for text in ["$pesel()", "$pesel(x)", "$pesel 30 30", "$pesel k m", "$pesel 30 1990-05-12",
                     "$pesel(151)", "$pesel(-1)", "$pesel(2001-02-29)", "$pesel(1799-12-31)",
                     "$pesel(2300-01-01)", "$pesel(1990-5-12)", "$pesel(20-)", "$pesel(k"] {
            #expect(MockMarker.parse(text) == nil, "\(text)")
        }
    }

    @Test func parametersWithoutParentheses() {
        #expect(MockMarker.parse("$int 2 5") == .int(min: 2, max: 5))
        #expect(MockMarker.parse("$int(2 5)") == .int(min: 2, max: 5))
        #expect(MockMarker.parse("$int  2 ,5 ") == .int(min: 2, max: 5))
        #expect(MockMarker.parse("$string 20") == .string(length: 20))
        for text in ["$int 2", "$uuid 5", "$int 2 5)", "$string 0"] {
            #expect(MockMarker.parse(text) == nil, "\(text)")
        }
    }

    @Test func peselDisplayIsCanonical() {
        #expect(MockMarker.pesel(.init()).display == "$pesel")
        #expect(MockMarker.parse("$pesel k 30-20")?.display == "$pesel(20-30,k)")
        #expect(MockMarker.parse("$pesel 30 M")?.display == "$pesel(30,m)")
        #expect(MockMarker.parse("$pesel(1990-05-12)")?.display == "$pesel(1990-05-12)")
        #expect(MockMarker.parse("$pesel(k)")?.display == "$pesel(k)")
    }
}
