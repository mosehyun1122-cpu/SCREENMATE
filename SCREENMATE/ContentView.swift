

import SwiftUI

import UIKit

import PhotosUI

import Vision

import ImageIO

import FoundationModels

import EventKit



// MARK: - 1. OCR 데이터 모델



struct OCRTextBlock: Identifiable, Sendable {

    let id: Int

    let text: String

    let x: Double

    let y: Double

    let width: Double

    let height: Double

    let confidence: Float

}



// MARK: - 2. AI 모델



@available(iOS 26.0, *)

@Generable

struct ScreenmateOverview {

    @Guide(description: "이미지의 핵심 내용을 한국어 한 문장으로 요약한다.")

    var summary: String

}



@available(iOS 26.0, *)

@Generable

struct ScreenmateItem {

    @Guide(description: "정보 종류. 일정만 추출한다.")

    var category: String



    @Guide(description: "일정 제목")

    var title: String



    @Guide(description: "시작 날짜. 예: 8/12. 날짜가 없으면 빈 문자열")

    var startDate: String



    @Guide(description: "종료 날짜. 예: 8/18. 날짜가 없으면 빈 문자열")

    var endDate: String



    @Guide(description: "해당 일정과 직접 관련된 장소. 없으면 빈 문자열")

    var placeCandidate: String

    @Guide(description: "이미지와 OCR 원문을 근거로 추정한 일정 정보의 신뢰도. 0부터 100 사이의 정수. 실제 정답 확률이 아니라 AI의 판단 점수")

    var confidence: Int

}



@available(iOS 26.0, *)

@Generable

struct ScreenmateAnalysis {

    @Guide(description: "이미지에서 추출한 일정 목록")

    var items: [ScreenmateItem]

}



// MARK: - 3. 화면 표시용 모델



struct ScreenmateDisplayItem: Identifiable {

    let id = UUID()



    var title: String

    var startDate: String

    var endDate: String

    var placeCandidate: String
    var confidence: Int



    var hasPlace: Bool {

        !placeCandidate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

    }



    var periodText: String {

        if startDate.isEmpty && endDate.isEmpty {

            return ""

        }



        if !startDate.isEmpty && endDate.isEmpty {

            return startDate

        }



        if startDate.isEmpty {

            return endDate

        }



        if startDate == endDate {

            return startDate

        }



        return "\(startDate) ~ \(endDate)"

    }

}



// MARK: - 4. 메인 화면



struct ContentView: View {



    @State private var selectedItem: PhotosPickerItem?

    @State private var selectedImage: UIImage?



    @State private var extractedText = ""

    @State private var ocrBlocks: [OCRTextBlock] = []



    @State private var imageSummary = ""

    @State private var analysisResults: [ScreenmateDisplayItem] = []



    @State private var isLoading = false

    @State private var isAnalyzing = false

    @State private var isSavingToCalendar = false



    @State private var hasAnalyzed = false



    // 일정 선택 상태

    @State private var selectedScheduleIDs: Set<UUID> = []



    // 저장 완료 상태

    @State private var savedScheduleIDs: Set<UUID> = []



    // 목록 / 날짜 탭

    @State private var selectedTab = 0



    // 달력 표시 월

    @State private var displayedMonth = Calendar.current.dateInterval(

        of: .month,

        for: Date()

    )?.start ?? Date()



    // 달력에서 선택한 날짜

    @State private var selectedCalendarDate: Date?



    @State private var statusMessage = ""

    // 알림 프리셋: -1 끔, 1 하루 전 08:00, 2 하루 전 12:00, 3 당일 08:00
    @State private var defaultReminderPreset = 1

    // 일정별 알림 설정. 값이 없으면 기본 설정 사용
    @State private var reminderOverrides: [UUID: Int] = [:]
    @State private var customReminderDates: [UUID: Date] = [:]

    // 직접 알림 시각 편집 시트
    @State private var showCustomReminderSheet = false
    @State private var editingReminderItemID: UUID?
    @State private var customReminderDate = Date()

    // 중복 일정 경고 상태
    @State private var showDuplicateConfirmation = false
    @State private var pendingDuplicateIDs: Set<UUID> = []
    @State private var pendingDuplicateTitles: [String] = []



    private let calendar = Calendar.current



    private let weekdays = ["일", "월", "화", "수", "목", "금", "토"]



    var body: some View {



        NavigationStack {



            ScrollView {



                VStack(spacing: 14) {



                    // 제목



                    VStack(spacing: 5) {



                        Text("SCREENMATE")

                            .font(.largeTitle)

                            .fontWeight(.bold)



                        Text("스크린샷 속 일정을 자동으로 정리해 보세요.")

                            .font(.subheadline)

                            .foregroundStyle(.secondary)

                    }

                    .padding(.top, 12)



                    // 사진 선택 / AI 분석 버튼



                    if selectedImage != nil &&

                        !extractedText.isEmpty &&

                        !hasAnalyzed {



                        Button {

                            Task {

                                await analyzeWithAI()

                            }

                        } label: {



                            Label(

                                isAnalyzing ? "이미지 분석 중..." : "AI 분석하기",

                                systemImage: "sparkles"

                            )

                            .font(.headline)

                            .foregroundStyle(.white)

                            .frame(maxWidth: .infinity)

                            .padding()

                            .background(Color.purple)

                            .clipShape(RoundedRectangle(cornerRadius: 12))

                        }

                        .disabled(isAnalyzing || isLoading)



                    } else {



                        PhotosPicker(

                            selection: $selectedItem,

                            matching: .images

                        ) {



                            Label(

                                "스크린샷 선택하기",

                                systemImage: "photo"

                            )

                            .font(.headline)

                            .foregroundStyle(.white)

                            .frame(maxWidth: .infinity)

                            .padding()

                            .background(Color.blue)

                            .clipShape(RoundedRectangle(cornerRadius: 12))

                        }

                        .disabled(isLoading || isAnalyzing)

                    }



                    // 진행 중 / 오류 메시지



                    if !statusMessage.isEmpty {

                        Text(statusMessage)

                            .font(.caption)

                            .foregroundStyle(.secondary)

                            .frame(maxWidth: .infinity, alignment: .leading)

                    }



                    // 이미지 전체 요약



                    if !imageSummary.isEmpty {



                        VStack(alignment: .leading, spacing: 8) {



                            Label(

                                "이미지 전체 요약",

                                systemImage: "text.alignleft"

                            )

                            .font(.headline)



                            Text(imageSummary)

                                .font(.subheadline)

                                .frame(maxWidth: .infinity, alignment: .leading)

                                .padding(12)

                                .background(Color.blue.opacity(0.08))

                                .clipShape(RoundedRectangle(cornerRadius: 12))

                        }

                    }



                    // 일정 탭



                    if !analysisResults.isEmpty {



                        scheduleTabHeader
                        reminderSettings



                        if selectedTab == 0 {

                            scheduleList

                        } else {

                            calendarView

                        }

                    }



                    // 이미지 로딩



                    if isLoading {

                        ProgressView("이미지의 글자를 추출하고 있습니다...")

                            .padding()

                    }



                    // 선택한 이미지



                    if let selectedImage {



                        VStack(alignment: .leading, spacing: 8) {



                            Text("선택한 이미지")

                                .font(.headline)



                            Image(uiImage: selectedImage)

                                .resizable()

                                .scaledToFit()

                                .frame(maxHeight: 220)

                                .frame(maxWidth: .infinity)

                                .clipShape(RoundedRectangle(cornerRadius: 12))

                        }

                    }

                }

                .padding(.horizontal, 16)

                .padding(.bottom, 16)

            }

            .navigationBarHidden(true)



            // 하단 고정 저장 버튼



            .safeAreaInset(edge: .bottom, spacing: 0) {



                if !analysisResults.isEmpty {

                    bottomActionBar

                }

            }



            // 사진 선택 감지



            .onChange(of: selectedItem) { _, newItem in



                guard let newItem else {

                    return

                }



                Task {

                    await loadImage(from: newItem)

                }

            }
            .confirmationDialog(
                "중복 가능성이 있는 일정이 있습니다.",
                isPresented: $showDuplicateConfirmation,
                titleVisibility: .visible
            ) {
                Button("중복 일정 제외하고 저장") {
                    let duplicateIDs = pendingDuplicateIDs
                    Task {
                        await saveSelectedSchedulesToCalendar(
                            skipDuplicateCheck: true,
                            excludingDuplicateIDs: duplicateIDs
                        )
                    }
                }

                Button("중복 포함하여 저장", role: .destructive) {
                    Task {
                        await saveSelectedSchedulesToCalendar(
                            skipDuplicateCheck: true
                        )
                    }
                }

                Button("취소", role: .cancel) {
                    pendingDuplicateIDs = []
                    pendingDuplicateTitles = []
                }
            } message: {
                Text(
                    pendingDuplicateTitles.isEmpty
                    ? "기존 캘린더에 비슷한 일정이 있습니다."
                    : pendingDuplicateTitles.joined(separator: "\n")
                )
            }
            .sheet(isPresented: $showCustomReminderSheet) {
                NavigationStack {
                    Form {
                        DatePicker(
                            "알림 날짜와 시간",
                            selection: $customReminderDate,
                            in: Date()...,
                            displayedComponents: [.date, .hourAndMinute]
                        )
                    }
                    .navigationTitle("알림 직접 수정")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("취소") {
                                showCustomReminderSheet = false
                                editingReminderItemID = nil
                            }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("저장") {
                                if let id = editingReminderItemID {
                                    customReminderDates[id] = customReminderDate
                                    reminderOverrides[id] = 4
                                }
                                showCustomReminderSheet = false
                                editingReminderItemID = nil
                            }
                        }
                    }
                }
                .presentationDetents([.medium])
            }

        }

    }





    // MARK: - 5. 일정 탭 헤더



    private var scheduleTabHeader: some View {



        let availableItems = analysisResults.filter {

            !savedScheduleIDs.contains($0.id)

        }



        let allSelected = !availableItems.isEmpty &&

            availableItems.allSatisfy {

                selectedScheduleIDs.contains($0.id)

            }



        return HStack(spacing: 8) {



            HStack(spacing: 3) {



                tabButton(title: "목록", index: 0)



                tabButton(title: "날짜", index: 1)

            }

            .padding(4)

            .background(Color.gray.opacity(0.10))

            .clipShape(RoundedRectangle(cornerRadius: 11))



            Spacer(minLength: 2)



            Text("(\(analysisResults.count)/\(selectedScheduleIDs.count))")

                .font(.caption)

                .fontWeight(.semibold)

                .monospacedDigit()



            Button {



                if allSelected {

                    selectedScheduleIDs.subtract(

                        Set(availableItems.map { $0.id })

                    )

                } else {

                    selectedScheduleIDs.formUnion(

                        availableItems.map { $0.id }

                    )

                }



            } label: {



                Text(allSelected ? "전체 해제" : "전체 선택")

                    .font(.caption)

                    .fontWeight(.semibold)

                    .foregroundStyle(.blue)

                    .padding(.horizontal, 10)

                    .padding(.vertical, 9)

                    .background(Color.blue.opacity(0.10))

                    .clipShape(RoundedRectangle(cornerRadius: 8))

            }

            .buttonStyle(.plain)

            .disabled(availableItems.isEmpty)

        }

    }



    private func tabButton(

        title: String,

        index: Int

    ) -> some View {



        Button {



            withAnimation(.easeInOut(duration: 0.15)) {

                selectedTab = index

            }



        } label: {



            Text(title)

                .font(.subheadline)

                .fontWeight(.semibold)

                .foregroundStyle(

                    selectedTab == index ? .white : .primary

                )

                .padding(.horizontal, 20)

                .padding(.vertical, 9)

                .background {



                    if selectedTab == index {

                        RoundedRectangle(cornerRadius: 8)

                            .fill(Color.blue)

                    }

                }

        }

        .buttonStyle(.plain)

    }





    // MARK: - 기본 알림 설정

    private var reminderSettings: some View {
        HStack(alignment: .center, spacing: 10) {
            Label("기본 알림", systemImage: "bell")
                .font(.subheadline)
                .fontWeight(.semibold)
                .frame(maxHeight: .infinity, alignment: .center)

            Spacer(minLength: 8)

            Picker("기본 알림", selection: $defaultReminderPreset) {
                Text("알림 없음").tag(-1)
                Text("하루 전 오전 8:00").tag(1)
                Text("하루 전 자정 12:00").tag(2)
                Text("당일 오전 8:00").tag(3)
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(minHeight: 44, alignment: .center)
        }
        .frame(minHeight: 54, alignment: .center)
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(Color.gray.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }



    // MARK: - 6. 목록 탭



    private var scheduleList: some View {



        LazyVStack(spacing: 10) {



            ForEach(analysisResults) { item in

                resultCard(item)

            }

        }

    }



    // MARK: - 7. 일정 카드



    private func resultCard(
        _ item: ScreenmateDisplayItem
    ) -> some View {

        let isSelected = selectedScheduleIDs.contains(item.id)
        let isSaved = savedScheduleIDs.contains(item.id)
        let reminder = reminderOverrides[item.id] ?? defaultReminderPreset

        let reminderLabel: String = {
            switch reminder {
            case -1: return "끔"
            case 1: return "전날 8시"
            case 2: return "전날 12시"
            case 3: return "당일 8시"
            case 4: return "직접"
            default: return "기본"
            }
        }()

        return HStack(spacing: 8) {
            Button {
                toggleSchedule(item)
            } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            Text(item.title)
                                .font(.headline)
                                .multilineTextAlignment(.leading)
                                .lineLimit(2)

                            HStack(spacing: 3) {
                                Image(systemName: "sparkles")
                                Text("일치율\(min(100, max(0, item.confidence)))%")
                            }
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(
                                item.confidence >= 80 ? .green :
                                item.confidence >= 50 ? .orange : .red
                            )
                            .fixedSize()
                        }

                        Label(item.periodText, systemImage: "calendar")
                            .font(.caption)
                            .lineLimit(2)

                        if item.hasPlace {
                            Label(item.placeCandidate, systemImage: "mappin.and.ellipse")
                                .font(.caption)
                                .lineLimit(2)
                        }
                    }

                    Spacer(minLength: 4)

                    Image(systemName: isSaved || isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 27))
                }
                .foregroundStyle(isSaved || isSelected ? .white : .primary)
                .padding(15)
                .frame(maxWidth: .infinity, minHeight: 85, alignment: .leading)
                .background(
                    isSaved ? Color.green :
                    isSelected ? Color.blue : Color.purple.opacity(0.08)
                )
                .clipShape(RoundedRectangle(cornerRadius: 13))
                .contentShape(RoundedRectangle(cornerRadius: 13))
            }
            .buttonStyle(.plain)
            .disabled(isSaved)

            if !isSaved {
                Menu {
                    Button("기본 설정 사용") {
                        reminderOverrides.removeValue(forKey: item.id)
                        customReminderDates.removeValue(forKey: item.id)
                    }

                    Button("알림 없음") {
                        reminderOverrides[item.id] = -1
                        customReminderDates.removeValue(forKey: item.id)
                    }

                    Button("하루 전 오전 8:00") {
                        reminderOverrides[item.id] = 1
                        customReminderDates.removeValue(forKey: item.id)
                    }

                    Button("하루 전 자정 12:00") {
                        reminderOverrides[item.id] = 2
                        customReminderDates.removeValue(forKey: item.id)
                    }
                    
                    Button("당일 오전 8:00") {
                        reminderOverrides[item.id] = 3
                        customReminderDates.removeValue(forKey: item.id)
                    }

                    Button("직접 수정") {
                        editingReminderItemID = item.id
                        let suggestedDate = customReminderDates[item.id]
                            ?? defaultCustomReminderDate(for: item)
                            ?? Date().addingTimeInterval(3600)
                        customReminderDate = max(suggestedDate, Date().addingTimeInterval(60))
                        showCustomReminderSheet = true
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: "bell.badge")
                            .font(.system(size: 17))
                        Text(reminderLabel)
                            .font(.system(size: 10, weight: .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.secondary)
                    .frame(width: 52, height: 58)
                    .background(Color.gray.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
        }
    }


    private func defaultCustomReminderDate(for item: ScreenmateDisplayItem) -> Date? {
        guard let range = resolvedDateRange(for: item) else { return nil }
        let eventDay = calendar.startOfDay(for: range.start)
        let previousDay = calendar.date(byAdding: .day, value: -1, to: eventDay) ?? eventDay
        return calendar.date(bySettingHour: 8, minute: 0, second: 0, of: previousDay)
    }


    private func reminderDate(for preset: Int, item: ScreenmateDisplayItem) -> Date? {
        guard let range = resolvedDateRange(for: item) else { return nil }
        let eventDay = calendar.startOfDay(for: range.start)

        switch preset {
        case 1:
            let day = calendar.date(byAdding: .day, value: -1, to: eventDay) ?? eventDay
            return calendar.date(bySettingHour: 8, minute: 0, second: 0, of: day)
        case 2:
            let day = calendar.date(byAdding: .day, value: -1, to: eventDay) ?? eventDay
            return calendar.date(bySettingHour: 0, minute: 0, second: 0, of: day)
        case 3:
            return calendar.date(bySettingHour: 8, minute: 0, second: 0, of: eventDay)
        case 4:
            return customReminderDates[item.id]
        default:
            return nil
        }
    }



    // MARK: - 8. 달력 화면



    private var calendarView: some View {



        VStack(spacing: 12) {



            // 월 이동



            HStack {



                Button {

                    changeMonth(by: -1)

                } label: {

                    Image(systemName: "chevron.left")

                        .font(.headline)

                        .padding(8)

                }



                Spacer()



                Text(displayedMonth.formatted(

                    .dateTime.year().month()

                ))

                .font(.headline)

                .fontWeight(.bold)



                Spacer()



                Button {

                    changeMonth(by: 1)

                } label: {

                    Image(systemName: "chevron.right")

                        .font(.headline)

                        .padding(8)

                }

            }



            // 요일



            HStack(spacing: 0) {



                ForEach(Array(weekdays.enumerated()), id: \.offset) { index, day in



                    Text(day)

                        .font(.caption)

                        .fontWeight(.semibold)

                        .foregroundStyle(

                            index == 0 ? .red :

                            index == 6 ? .blue :

                            .secondary

                        )

                        .frame(maxWidth: .infinity)

                }

            }



            // 날짜 및 기간형 일정 버튼



            VStack(spacing: 8) {



                ForEach(Array(calendarWeeks.enumerated()), id: \.offset) { _, week in



                    calendarWeekRow(week)

                }

            }



            Divider()

                .padding(.vertical, 4)



            // 선택한 날짜의 일정



            if let selectedCalendarDate {



                VStack(alignment: .leading, spacing: 10) {



                    Text(selectedCalendarDate.formatted(

                        .dateTime.year().month().day().locale(Locale(identifier: "ko_KR"))

                    ))

                    .font(.headline)



                    let dayItems = schedules(on: selectedCalendarDate)



                    if dayItems.isEmpty {



                        Text("이 날짜에는 등록된 일정이 없습니다.")

                            .font(.caption)

                            .foregroundStyle(.secondary)

                            .frame(maxWidth: .infinity, alignment: .leading)

                            .padding(.vertical, 8)



                    } else {



                        ForEach(dayItems) { item in

                            resultCard(item)

                        }

                    }

                }

                .frame(maxWidth: .infinity, alignment: .leading)



            } else {



                Text("날짜를 선택하면 해당 날짜의 일정을 확인할 수 있어요.")

                    .font(.caption)

                    .foregroundStyle(.secondary)

                    .frame(maxWidth: .infinity, alignment: .leading)

            }

        }

        .padding(.vertical, 5)

    }



    // MARK: - 9. 달력 주간 데이터



    private var calendarWeeks: [[Date]] {



        guard let monthInterval = calendar.dateInterval(

            of: .month,

            for: displayedMonth

        ) else {

            return []

        }



        let firstDay = monthInterval.start



        let weekday = calendar.component(.weekday, from: firstDay)



        let gridStart = calendar.date(

            byAdding: .day,

            value: -(weekday - 1),

            to: firstDay

        ) ?? firstDay



        var weeks: [[Date]] = []



        for weekIndex in 0..<6 {



            var week: [Date] = []



            for dayIndex in 0..<7 {



                let offset = weekIndex * 7 + dayIndex



                if let date = calendar.date(

                    byAdding: .day,

                    value: offset,

                    to: gridStart

                ) {

                    week.append(date)

                }

            }



            weeks.append(week)

        }



        return weeks.filter { week in

            week.contains {

                calendar.isDate($0, equalTo: displayedMonth, toGranularity: .month)

            }

        }

    }





    // MARK: - 10. 주간 달력 행



    private func calendarWeekRow(

        _ week: [Date]

    ) -> some View {



        let segments = weekSegments(week)



        let barHeight: CGFloat = 55

        let barSpacing: CGFloat = 5



        let barsHeight =

            CGFloat(segments.count) * barHeight

            + CGFloat(max(0, segments.count - 1)) * barSpacing



        return VStack(spacing: 3) {



            // 날짜 숫자

            HStack(spacing: 0) {



                ForEach(week, id: \.self) { date in



                    let isCurrentMonth = calendar.isDate(

                        date,

                        equalTo: displayedMonth,

                        toGranularity: .month

                    )



                    let isDateSelected = selectedCalendarDate.map {

                        calendar.isDate($0, inSameDayAs: date)

                    } ?? false



                    Button {



                        selectedCalendarDate = date



                    } label: {



                        Text("\(calendar.component(.day, from: date))")

                            .font(.caption2)

                            .fontWeight(

                                calendar.isDateInToday(date) ? .bold : .regular

                            )

                            .foregroundStyle(

                                isDateSelected

                                ? .white

                                : !isCurrentMonth

                                ? Color.gray.opacity(0.35)

                                : calendar.component(.weekday, from: date) == 1

                                ? .red

                                : calendar.component(.weekday, from: date) == 7

                                ? .blue

                                : .primary

                            )

                            .frame(maxWidth: .infinity)

                            .frame(height: 22)

                            .background {



                                if isDateSelected {

                                    Circle()

                                        .fill(Color.blue)

                                        .frame(width: 22, height: 22)

                                }

                            }

                            .contentShape(Rectangle())

                    }

                    .buttonStyle(.plain)

                }

            }



            // 일정이 있는 주에만 일정 영역 표시

            if !segments.isEmpty {



                GeometryReader { geometry in



                    let cellWidth = geometry.size.width / 7



                    VStack(spacing: barSpacing) {



                        ForEach(segments, id: \.item.id) { segment in



                            HStack(spacing: 0) {



                                Color.clear

                                    .frame(

                                        width: cellWidth * CGFloat(segment.startOffset)

                                    )



                                calendarEventBar(

                                    segment.item,

                                    segment.dayCount,

                                    cellWidth

                                )



                                Spacer(minLength: 0)

                            }

                        }

                    }

                }

                .frame(height: barsHeight)

            }

        }

    }





    // MARK: - 11. 일정 막대의 주간 위치 계산



    private struct WeekSegment {

        let item: ScreenmateDisplayItem

        let startOffset: Int

        let dayCount: Int

    }



    private func weekSegments(

        _ week: [Date]

    ) -> [WeekSegment] {



        guard let first = week.first,

              let last = week.last else {

            return []

        }



        let weekStart = calendar.startOfDay(for: first)



        let weekEnd = calendar.date(

            byAdding: .day,

            value: 1,

            to: calendar.startOfDay(for: last)

        ) ?? last



        var segments: [WeekSegment] = []



        for item in analysisResults {



            guard let range = resolvedDateRange(for: item) else {

                continue

            }



            let eventStart = calendar.startOfDay(for: range.start)

            let eventEnd = calendar.startOfDay(for: range.end)



            guard eventStart < weekEnd && eventEnd >= weekStart else {

                continue

            }



            let visibleStart = max(eventStart, weekStart)

            let visibleEnd = min(eventEnd, calendar.date(

                byAdding: .day,

                value: -1,

                to: weekEnd

            ) ?? weekEnd)



            let startOffset = calendar.dateComponents(

                [.day],

                from: weekStart,

                to: visibleStart

            ).day ?? 0



            let dayCount = (calendar.dateComponents(

                [.day],

                from: visibleStart,

                to: visibleEnd

            ).day ?? 0) + 1



            segments.append(

                WeekSegment(

                    item: item,

                    startOffset: max(0, startOffset),

                    dayCount: max(1, dayCount)

                )

            )

        }



        return segments.sorted {

            $0.startOffset < $1.startOffset

        }

    }



    // MARK: - 12. 기간형 일정 버튼





private func calendarEventBar(

    _ item: ScreenmateDisplayItem,

    _ dayCount: Int,

    _ cellWidth: CGFloat

) -> some View {



    let isSelected = selectedScheduleIDs.contains(item.id)

    let isSaved = savedScheduleIDs.contains(item.id)



    return Button {



        toggleSchedule(item)



    } label: {



        HStack(spacing: 5) {



            if isSelected || isSaved {

                Image(systemName: "checkmark")

                    .font(.system(size: 11, weight: .bold))

            }



            Text(item.title)

                .font(.system(size: 11, weight: .semibold))

                .lineLimit(1)



            Spacer(minLength: 0)

        }

        .foregroundStyle(

            isSaved || isSelected ? .white : .primary

        )

        .padding(.horizontal, 6)

        .frame(

            width: max(10, cellWidth * CGFloat(dayCount) - 2),

            height: 55

        )

        .background(

            isSaved

            ? Color.green

            : isSelected

            ? Color.blue

            : Color.purple.opacity(0.18)

        )

        .clipShape(RoundedRectangle(cornerRadius: 7))

        .contentShape(RoundedRectangle(cornerRadius: 7))

    }

    .buttonStyle(.plain)

    .disabled(isSaved)

}





    // MARK: - 13. 날짜별 일정 검색



    private func schedules(

        on date: Date

    ) -> [ScreenmateDisplayItem] {



        analysisResults.filter { item in



            guard let range = resolvedDateRange(for: item) else {

                return false

            }



            let target = calendar.startOfDay(for: date)

            let start = calendar.startOfDay(for: range.start)

            let end = calendar.startOfDay(for: range.end)



            return target >= start && target <= end

        }

    }



    // MARK: - 14. 일정 날짜 범위 계산



    private func resolvedDateRange(

        for item: ScreenmateDisplayItem

    ) -> (start: Date, end: Date)? {



        guard let startResult = parseDate(item.startDate) ??

                parseDate(item.endDate) else {

            return nil

        }



        let start = startResult.date



        var end = parseDate(item.endDate)?.date ?? start



        // 연도가 없는 일정의 종료일이 시작일보다 빠르면 다음 해로 처리



        if !item.startDate.isEmpty &&

            !item.endDate.isEmpty &&

            end < start {



            end = calendar.date(

                byAdding: .year,

                value: 1,

                to: end

            ) ?? end

        }



        return (start, end)

    }



    // MARK: - 15. 월 이동



    private func changeMonth(by value: Int) {



        guard let newMonth = calendar.date(

            byAdding: .month,

            value: value,

            to: displayedMonth

        ) else {

            return

        }



        withAnimation(.easeInOut(duration: 0.2)) {

            displayedMonth = newMonth

        }



        selectedCalendarDate = nil

    }



    // MARK: - 16. 일정 선택 및 해제



    private func toggleSchedule(

        _ item: ScreenmateDisplayItem

    ) {



        guard !savedScheduleIDs.contains(item.id) else {

            return

        }



        if selectedScheduleIDs.contains(item.id) {

            selectedScheduleIDs.remove(item.id)

        } else {

            selectedScheduleIDs.insert(item.id)

        }

    }



    // MARK: - 17. 하단 고정 저장 버튼



    private var bottomActionBar: some View {



        Button {



            Task {

                await saveSelectedSchedulesToCalendar()

            }



        } label: {



            HStack(spacing: 10) {



                if isSavingToCalendar {



                    ProgressView()

                        .tint(.white)



                    Text("캘린더에 추가하는 중...")



                } else {



                    Image(systemName: "calendar.badge.plus")



                    Text(

                        "선택한 일정 \(selectedScheduleIDs.count)개 캘린더에 추가"

                    )

                }

            }

            .font(.headline)

            .foregroundStyle(.white)

            .frame(maxWidth: .infinity)

            .padding(.vertical, 15)

            .background(

                selectedScheduleIDs.isEmpty || isSavingToCalendar

                ? Color.gray

                : Color.blue

            )

            .clipShape(RoundedRectangle(cornerRadius: 13))

        }

        .disabled(

            selectedScheduleIDs.isEmpty ||

            isSavingToCalendar

        )

        .padding(.horizontal, 16)

        .padding(.top, 10)

        .padding(.bottom, 6)

        .background(.ultraThinMaterial)

    }



    // MARK: - 18. 사진 불러오기



    @MainActor

    private func loadImage(from item: PhotosPickerItem) async {



        isLoading = true



        hasAnalyzed = false

        selectedImage = nil



        extractedText = ""

        ocrBlocks = []

        imageSummary = ""

        analysisResults = []



        selectedScheduleIDs = []

        savedScheduleIDs = []
        reminderOverrides = [:]
        customReminderDates = [:]



        selectedTab = 0

        selectedCalendarDate = nil



        statusMessage = ""



        do {



            guard let data = try await item.loadTransferable(type: Data.self),

                  let image = UIImage(data: data) else {



                statusMessage = "이미지를 불러오지 못했습니다."

                isLoading = false

                return

            }



            selectedImage = image



            let blocks = try await Task.detached(

                priority: .userInitiated

            ) {

                try Self.recognizeTextWithPositions(from: data)

            }.value



            ocrBlocks = blocks



            extractedText = blocks.map {

                $0.text

            }

            .joined(separator: "\n")



            if blocks.isEmpty {



                extractedText = "이미지에서 글자를 찾지 못했습니다."

                statusMessage = "텍스트를 인식하지 못했습니다."



            } else {



                statusMessage = ""

            }



        } catch {



            statusMessage = "이미지 분석 오류: \(error.localizedDescription)"

        }



        isLoading = false

    }



    // MARK: - 19. OCR 위치 추출



    nonisolated private static func recognizeTextWithPositions(

        from data: Data

    ) throws -> [OCRTextBlock] {



        guard let source = CGImageSourceCreateWithData(data as CFData, nil),

              let originalImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {

            return []

        }



        var allBlocks = try performOCR(on: originalImage)



        if let enlargedImage = upscaleImage(originalImage, scale: 2.0) {

            allBlocks.append(contentsOf: try performOCR(on: enlargedImage))

        }



        var uniqueBlocks: [(

            text: String,

            x: Double,

            y: Double,

            width: Double,

            height: Double,

            confidence: Float

        )] = []



        for block in allBlocks {



            let normalizedText = normalizeOCRText(block.text)



            guard !normalizedText.isEmpty else {

                continue

            }



            if let index = uniqueBlocks.firstIndex(where: {



                normalizeOCRText($0.text) == normalizedText &&

                abs($0.x - block.x) < 0.025 &&

                abs($0.y - block.y) < 0.025



            }) {



                if block.confidence > uniqueBlocks[index].confidence {

                    uniqueBlocks[index] = block

                }



            } else {



                uniqueBlocks.append(block)

            }

        }



        let sortedBlocks = uniqueBlocks.sorted {



            if abs($0.y - $1.y) > 0.035 {

                return $0.y < $1.y

            }



            return $0.x < $1.x

        }



        return sortedBlocks.enumerated().map { index, block in



            OCRTextBlock(

                id: index,

                text: block.text,

                x: block.x,

                y: block.y,

                width: block.width,

                height: block.height,

                confidence: block.confidence

            )

        }

    }



    // MARK: - 20. 실제 OCR



    nonisolated private static func performOCR(

        on image: CGImage

    ) throws -> [(

        text: String,

        x: Double,

        y: Double,

        width: Double,

        height: Double,

        confidence: Float

    )] {



        let request = VNRecognizeTextRequest()



        request.recognitionLevel = .accurate

        request.recognitionLanguages = ["ko-KR", "en-US"]

        request.usesLanguageCorrection = true

        request.minimumTextHeight = 0.003



        let handler = VNImageRequestHandler(cgImage: image)



        try handler.perform([request])



        return (request.results ?? []).compactMap { observation in



            guard let recognizedText = observation.topCandidates(1).first else {

                return nil

            }



            let box = observation.boundingBox



            return (

                text: recognizedText.string,

                x: Double(box.minX),

                y: 1.0 - Double(box.maxY),

                width: Double(box.width),

                height: Double(box.height),

                confidence: observation.confidence

            )

        }

    }



    // MARK: - 21. 이미지 확대



    nonisolated private static func upscaleImage(

        _ image: CGImage,

        scale: CGFloat

    ) -> CGImage? {



        let width = Int(CGFloat(image.width) * scale)

        let height = Int(CGFloat(image.height) * scale)



        guard width > 0 && height > 0 else {

            return nil

        }



        guard let context = CGContext(

            data: nil,

            width: width,

            height: height,

            bitsPerComponent: 8,

            bytesPerRow: 0,

            space: CGColorSpaceCreateDeviceRGB(),

            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue

        ) else {

            return nil

        }



        context.interpolationQuality = .high



        context.draw(

            image,

            in: CGRect(x: 0, y: 0, width: width, height: height)

        )



        return context.makeImage()

    }



    nonisolated private static func normalizeOCRText(

        _ text: String

    ) -> String {



        text.lowercased().filter {

            $0.isLetter || $0.isNumber

        }

    }



    // MARK: - 22. AI 분석



    @MainActor

    private func analyzeWithAI() async {



        guard !isAnalyzing else {

            return

        }



        guard let image = selectedImage,

              let cgImage = image.cgImage else {



            statusMessage = "이미지를 다시 선택해 주세요."

            return

        }



        guard !extractedText.isEmpty else {



            statusMessage = "이미지에서 글자를 추출하지 못했습니다."

            return

        }



        guard #available(iOS 26.0, *) else {



            statusMessage = "iOS 26 이상이 필요합니다."

            return

        }



        isAnalyzing = true



        imageSummary = ""

        analysisResults = []



        selectedScheduleIDs = []

        savedScheduleIDs = []
        reminderOverrides = [:]
        customReminderDates = [:]



        statusMessage = "이미지 전체 내용을 분석하고 있습니다..."



        switch SystemLanguageModel.default.availability {



        case .available:

            break



        case .unavailable(let reason):



            statusMessage = "AI 모델을 사용할 수 없습니다: \(reason)"

            isAnalyzing = false

            hasAnalyzed = true

            selectedItem = nil

            return

        }



        do {



            let session = LanguageModelSession()



            // 이미지 전체 요약



            let overviewResponse = try await session.respond(

                generating: ScreenmateOverview.self

            ) {



                """

                첨부된 이미지 전체를 직접 분석해라.



                이미지의 주제와 목적, 시각적 구성과 영역 간 관계를 파악해라.

                OCR 텍스트뿐 아니라 실제 이미지도 함께 분석해라.



                OCR 텍스트:



                \(extractedText)



                핵심 내용을 한국어 한 문장으로 요약해라.

                """



                Attachment(cgImage)

            }



            imageSummary = overviewResponse.content.summary



            statusMessage = "일정과 관련 장소를 분석하고 있습니다..."



            // 일정 추출



            let analysisResponse = try await session.respond(

                generating: ScreenmateAnalysis.self

            ) {



                """

                이미지에서 사용자가 캘린더에 등록할 일정을 추출해라.



                [이미지 전체 요약]

                \(imageSummary)



                [OCR 원문]

                \(extractedText)



                규칙:



                1. 날짜가 있는 일정, 약속, 행사, 여행, 모임, 공연 등을 추출해라.

                2. 날짜가 없는 장소 정보는 별도 결과로 만들지 마라.

                3. 날짜와 장소가 같은 행사에 속한다면 하나의 일정에 함께 넣어라.

                4. 날짜만 있고 장소가 없다면 일정만 추출해라.

                5. 장소만 있고 날짜가 없다면 추출하지 마라.

                6. 서로 관계없는 일정과 장소를 억지로 연결하지 마라.

                7. 서로 다른 일정은 별도 항목으로 추출해라.

                8. 하나의 항목에는 하나의 주요 일정만 담아라.

                9. 날짜 범위는 시작일과 종료일을 분리해라.

                10. 날짜가 하나만 있으면 startDate에 기록해라.

                11. 확인할 수 없는 연도나 날짜를 임의로 만들지 마라.

                12. 장소는 실제 방문 장소만 기록해라.

                13. 장소와 일정의 관계가 불분명하면 장소는 빈 문자열로 남겨라.

                14. 이미지에 없는 정보를 만들어내지 마라.

                15. 중복된 일정은 제거해라.

                16. 날짜가 없는 할 일과 단순 장소 정보는 제외해라.

                17. 모든 결과는 한국어로 작성해라.
                18. 각 일정의 confidence를 0~100 사이 정수로 작성해라.
                19. confidence는 OCR 원문과 이미지에서 제목·날짜·장소가 얼마나 명확하게 확인되는지에 대한 AI의 주관적 신뢰도 점수다.
                20. 실제 정답 확률이나 검증된 정확도로 표현하지 마라.
                21. 근거가 불분명하거나 OCR이 흐리면 낮은 점수를 부여해라.



                category는 항상 일정으로 작성해라.

                """



                Attachment(cgImage)

            }



            // 일정 카드 구성



            var displayItems: [ScreenmateDisplayItem] = []



            for item in analysisResponse.content.items {



                let startDate = item.startDate.trimmingCharacters(

                    in: .whitespacesAndNewlines

                )



                let endDate = item.endDate.trimmingCharacters(

                    in: .whitespacesAndNewlines

                )



                let place = item.placeCandidate.trimmingCharacters(

                    in: .whitespacesAndNewlines

                )



                guard !startDate.isEmpty || !endDate.isEmpty else {

                    continue

                }



                displayItems.append(

                    ScreenmateDisplayItem(

                        title: item.title,

                        startDate: startDate,

                        endDate: endDate,

                        placeCandidate: place,
                        confidence: min(100, max(0, item.confidence))

                    )

                )

            }



            analysisResults = displayItems



            if displayItems.isEmpty {



                statusMessage = "일정을 찾지 못했습니다. 날짜가 포함된 스크린샷인지 확인해 주세요."



            } else {



                statusMessage = ""



                // 추출된 일정 중 가장 빠른 날짜가 있는 달을 표시



                if let firstItem = displayItems.first,

                   let firstDate = resolvedDateRange(for: firstItem)?.start {



                    displayedMonth = calendar.dateInterval(

                        of: .month,

                        for: firstDate

                    )?.start ?? firstDate

                }

            }



            hasAnalyzed = true

            selectedItem = nil



        } catch {



            statusMessage = "AI 분석 오류: \(error.localizedDescription)"



            hasAnalyzed = true

            selectedItem = nil

        }



        isAnalyzing = false

    }



    // MARK: - 23. 날짜 해석



    private func parseDate(

        _ text: String

    ) -> (date: Date, yearWasAssumed: Bool)? {



        let trimmed = text.trimmingCharacters(

            in: .whitespacesAndNewlines

        )



        guard !trimmed.isEmpty else {

            return nil

        }



        let pattern = #"(?:(\d{4})\s*[년./-]\s*)?(\d{1,2})\s*[월./-]\s*(\d{1,2})\s*일?"#



        guard let regex = try? NSRegularExpression(pattern: pattern),

              let match = regex.firstMatch(

                in: trimmed,

                range: NSRange(trimmed.startIndex..., in: trimmed)

              ) else {

            return nil

        }



        func value(_ index: Int) -> Int? {



            guard let range = Range(match.range(at: index), in: trimmed) else {

                return nil

            }



            return Int(trimmed[range])

        }



        let year = value(1) ?? calendar.component(.year, from: Date())



        guard let month = value(2),

              let day = value(3) else {

            return nil

        }



        var components = DateComponents()

        components.year = year

        components.month = month

        components.day = day

        components.hour = 0

        components.minute = 0



        guard let date = calendar.date(from: components) else {

            return nil

        }



        let verified = calendar.dateComponents(

            [.year, .month, .day],

            from: date

        )



        guard verified.year == year,

              verified.month == month,

              verified.day == day else {

            return nil

        }



        return (date, value(1) == nil)

    }



    // MARK: - 24. 선택한 일정 전체 캘린더 저장



    @MainActor
    private func saveSelectedSchedulesToCalendar(
        skipDuplicateCheck: Bool = false,
        excludingDuplicateIDs: Set<UUID> = []
    ) async {

        guard !isSavingToCalendar else {
            return
        }

        let selectedItems = analysisResults.filter {
            selectedScheduleIDs.contains($0.id) &&
            !excludingDuplicateIDs.contains($0.id)
        }

        guard !selectedItems.isEmpty else {
            if !excludingDuplicateIDs.isEmpty {
                selectedScheduleIDs.subtract(excludingDuplicateIDs)
                statusMessage = "중복 의심 일정만 선택되어 있어 저장할 일정이 없습니다."
            }
            return
        }

        isSavingToCalendar = true
        let eventStore = EKEventStore()

        do {
            let granted = try await eventStore.requestFullAccessToEvents()

            guard granted else {
                statusMessage = "캘린더 접근 권한이 거부되었습니다. 설정에서 권한을 허용해 주세요."
                isSavingToCalendar = false
                return
            }

            if !skipDuplicateCheck {
                let duplicateIDs = findDuplicateScheduleIDs(
                    among: selectedItems,
                    eventStore: eventStore
                )

                if !duplicateIDs.isEmpty {
                    pendingDuplicateIDs = duplicateIDs
                    pendingDuplicateTitles = selectedItems
                        .filter { duplicateIDs.contains($0.id) }
                        .map { "• \($0.title) — \($0.periodText)" }

                    statusMessage = "중복 가능성이 있는 일정을 확인해 주세요."
                    isSavingToCalendar = false
                    showDuplicateConfirmation = true
                    return
                }
            }

            var newlySavedIDs: Set<UUID> = []

            for item in selectedItems {
                guard let range = resolvedDateRange(for: item) else {
                    continue
                }

                let startDate = calendar.startOfDay(for: range.start)
                let endDate = calendar.date(
                    byAdding: .day,
                    value: 1,
                    to: calendar.startOfDay(for: range.end)
                ) ?? range.end

                guard endDate > startDate else {
                    continue
                }

                guard let targetCalendar =
                    eventStore.defaultCalendarForNewEvents
                    ?? eventStore.calendars(for: .event).first(where: {
                        $0.allowsContentModifications
                    }) else {
                    continue
                }

                let event = EKEvent(eventStore: eventStore)
                event.title = item.title
                event.startDate = startDate
                event.endDate = endDate
                event.isAllDay = true
                event.calendar = targetCalendar

                if item.hasPlace {
                    event.location = item.placeCandidate
                }

                let reminderPreset = reminderOverrides[item.id] ?? defaultReminderPreset
                if let alarmDate = reminderDate(for: reminderPreset, item: item),
                   alarmDate > Date() {
                    event.alarms = [EKAlarm(absoluteDate: alarmDate)]
                } else {
                    event.alarms = nil
                }

                do {
                    try eventStore.save(event, span: .thisEvent)
                    newlySavedIDs.insert(item.id)
                } catch {
                    continue
                }
            }

            savedScheduleIDs.formUnion(newlySavedIDs)
            selectedScheduleIDs.subtract(newlySavedIDs)
            selectedScheduleIDs.subtract(excludingDuplicateIDs)

            if newlySavedIDs.isEmpty {
                statusMessage = "일정을 저장하지 못했습니다. 캘린더 권한과 저장 가능한 캘린더를 확인해 주세요."
            } else if !excludingDuplicateIDs.isEmpty {
                statusMessage = "\(newlySavedIDs.count)개 저장 완료 · 중복 의심 \(excludingDuplicateIDs.count)개 제외"
            } else {
                statusMessage = "\(newlySavedIDs.count)개 일정을 캘린더에 저장했습니다."
            }

            pendingDuplicateIDs = []
            pendingDuplicateTitles = []

        } catch {
            statusMessage = "캘린더 저장 오류: \(error.localizedDescription)"
        }

        isSavingToCalendar = false
    }


    // MARK: - 기존 캘린더 중복 검사

    private func findDuplicateScheduleIDs(
        among items: [ScreenmateDisplayItem],
        eventStore: EKEventStore
    ) -> Set<UUID> {

        var duplicates: Set<UUID> = []

        for item in items {
            guard let range = resolvedDateRange(for: item) else {
                continue
            }

            let candidateStart = calendar.startOfDay(for: range.start)
            let candidateEnd = calendar.date(
                byAdding: .day,
                value: 1,
                to: calendar.startOfDay(for: range.end)
            ) ?? range.end

            let predicate = eventStore.predicateForEvents(
                withStart: candidateStart,
                end: candidateEnd,
                calendars: nil
            )

            let existingEvents = eventStore.events(matching: predicate)
            let normalizedTitle = normalizeDuplicateText(item.title)
            let normalizedPlace = normalizeDuplicateText(item.placeCandidate)

            var hasMatch = false

            if !normalizedTitle.isEmpty {
                for existing in existingEvents {
                    let existingTitle = normalizeDuplicateText(existing.title ?? "")

                    if normalizedTitle != existingTitle {
                        continue
                    }

                    let existingPlace = normalizeDuplicateText(existing.location ?? "")
                    let placeIsCompatible =
                        normalizedPlace.isEmpty ||
                        existingPlace.isEmpty ||
                        normalizedPlace == existingPlace

                    if !placeIsCompatible {
                        continue
                    }

                    let existingStart = calendar.startOfDay(for: existing.startDate)
                    let existingEndExclusive: Date

                    if existing.isAllDay {
                        existingEndExclusive = existing.endDate
                    } else {
                        existingEndExclusive = calendar.date(
                            byAdding: .day,
                            value: 1,
                            to: existing.endDate
                        ) ?? existing.endDate
                    }

                    if existingStart < candidateEnd &&
                       existingEndExclusive > candidateStart {
                        hasMatch = true
                        break
                    }
                }
            }

            if hasMatch {
                duplicates.insert(item.id)
            }
        }

        return duplicates
    }


    private func normalizeDuplicateText(_ text: String) -> String {
        text.lowercased().filter {
            $0.isLetter || $0.isNumber
        }
    }

}
