

import UIKit

import UniformTypeIdentifiers

import Vision

import FoundationModels

import EventKit



// MARK: - AI 데이터 모델



@available(iOS 26.0, *)

@Generable

struct ScreenmateItem {

    @Guide(description: "일정 제목")

    var title: String



    @Guide(description: "시작 날짜. 예: 8/12. 날짜가 없으면 빈 문자열")

    var startDate: String



    @Guide(description: "종료 날짜. 예: 8/18. 날짜가 없으면 빈 문자열")

    var endDate: String



    @Guide(description: "해당 일정과 직접 관련된 장소. 없으면 빈 문자열")

    var placeCandidate: String


    @Guide(description: "OCR 원문에서 제목·날짜·장소가 얼마나 명확하게 확인되는지에 대한 AI의 주관적 신뢰도 점수. 0부터 100 사이 정수. 실제 정답 확률이 아님")
    var confidence: Int
}



@available(iOS 26.0, *)

@Generable

struct ScreenmateAnalysis {

    @Guide(description: "이미지에서 추출한 일정 목록")

    var items: [ScreenmateItem]

}



private struct AnalysisTimeoutError: Error { }



// MARK: - ShareViewController



class ShareViewController: UIViewController {



    private var sharedImage: UIImage?



    private let statusLabel = UILabel()

    private let loadingIndicator = UIActivityIndicatorView(style: .large)



    private let scrollView = UIScrollView()

    private let contentStack = UIStackView()



    private let resultHeaderLabel = UILabel()

    private let selectAllButton = UIButton(type: .system)

    private let saveCalendarButton = UIButton(type: .system)



    private let completionView = UIView()

    private let completionIcon = UIImageView()

    private let completionLabel = UILabel()



    private let eventStore = EKEventStore()



    private var isRecognizing = false

    private var isAnalyzing = false

    private var isSaving = false



    private var analyzedItems: [ScreenmateItem] = []

    private var selectedIndices = Set<Int>()

    private var savedIndices = Set<Int>()




    private var scheduleButtons: [UIButton] = []

    // MARK: - 알림 설정

    // 1: 하루 전 오전 8시, 2: 하루 전 자정, 3: 당일 오전 8시,
    // 4: 직접 설정, -1: 알림 없음
    private var defaultReminderPreset = 1
    private var defaultCustomReminderDate: Date?
    private var reminderOverrides: [Int: Int] = [:]
    private var customReminderDates: [Int: Date] = [:]



    // MARK: - 생명주기



    override func viewDidLoad() {

        super.viewDidLoad()



        setupUI()

        setupCompletionView()

        loadSharedImage()

    }



    // MARK: - 기본 UI



    private func setupUI() {



        view.backgroundColor = .systemBackground



        // 로딩 문구

        statusLabel.text = "공유된 이미지를 불러오는 중..."

        statusLabel.textAlignment = .center

        statusLabel.font = .systemFont(ofSize: 15, weight: .medium)

        statusLabel.numberOfLines = 0



        // 로딩 애니메이션

        loadingIndicator.hidesWhenStopped = true

        loadingIndicator.startAnimating()



        // 결과 제목

        resultHeaderLabel.text = "원하는 일정을 선택하세요"

        resultHeaderLabel.font = .boldSystemFont(ofSize: 17)



        // 전체 선택

        selectAllButton.setTitle("전체 선택", for: .normal)

        selectAllButton.contentHorizontalAlignment = .right

        selectAllButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)

        selectAllButton.addTarget(

            self,

            action: #selector(toggleSelectAll),

            for: .touchUpInside

        )



        // 캘린더 저장 버튼

        saveCalendarButton.setTitle(

            "선택한 일정 0개 캘린더에 추가",

            for: .normal

        )

        saveCalendarButton.titleLabel?.font = .boldSystemFont(ofSize: 16)

        saveCalendarButton.backgroundColor = .systemBlue

        saveCalendarButton.setTitleColor(.white, for: .normal)

        saveCalendarButton.layer.cornerRadius = 12

        saveCalendarButton.addTarget(

            self,

            action: #selector(saveSelectedToCalendar),

            for: .touchUpInside

        )



        // 일정 목록

        contentStack.axis = .vertical

        contentStack.spacing = 10

        contentStack.alignment = .fill



        contentStack.addArrangedSubview(resultHeaderLabel)

        contentStack.addArrangedSubview(selectAllButton)



        resultHeaderLabel.heightAnchor.constraint(equalToConstant: 28).isActive = true

        selectAllButton.heightAnchor.constraint(equalToConstant: 30).isActive = true



        scrollView.alwaysBounceVertical = true

        scrollView.isHidden = true



        view.addSubview(statusLabel)

        view.addSubview(loadingIndicator)

        view.addSubview(scrollView)

        view.addSubview(saveCalendarButton)



        scrollView.addSubview(contentStack)



        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        loadingIndicator.translatesAutoresizingMaskIntoConstraints = false

        scrollView.translatesAutoresizingMaskIntoConstraints = false

        contentStack.translatesAutoresizingMaskIntoConstraints = false

        saveCalendarButton.translatesAutoresizingMaskIntoConstraints = false



        NSLayoutConstraint.activate([



            loadingIndicator.centerXAnchor.constraint(

                equalTo: view.centerXAnchor

            ),

            loadingIndicator.centerYAnchor.constraint(

                equalTo: view.centerYAnchor,

                constant: -25

            ),



            statusLabel.topAnchor.constraint(

                equalTo: loadingIndicator.bottomAnchor,

                constant: 18

            ),

            statusLabel.leadingAnchor.constraint(

                greaterThanOrEqualTo: view.leadingAnchor,

                constant: 25

            ),

            statusLabel.trailingAnchor.constraint(

                lessThanOrEqualTo: view.trailingAnchor,

                constant: -25

            ),

            statusLabel.centerXAnchor.constraint(

                equalTo: view.centerXAnchor

            ),



            scrollView.topAnchor.constraint(

                equalTo: view.safeAreaLayoutGuide.topAnchor,

                constant: 15

            ),

            scrollView.leadingAnchor.constraint(

                equalTo: view.leadingAnchor,

                constant: 20

            ),

            scrollView.trailingAnchor.constraint(

                equalTo: view.trailingAnchor,

                constant: -20

            ),

            scrollView.bottomAnchor.constraint(

                equalTo: saveCalendarButton.topAnchor,

                constant: -10

            ),



            contentStack.topAnchor.constraint(

                equalTo: scrollView.contentLayoutGuide.topAnchor

            ),

            contentStack.leadingAnchor.constraint(

                equalTo: scrollView.contentLayoutGuide.leadingAnchor

            ),

            contentStack.trailingAnchor.constraint(

                equalTo: scrollView.contentLayoutGuide.trailingAnchor

            ),

            contentStack.bottomAnchor.constraint(

                equalTo: scrollView.contentLayoutGuide.bottomAnchor

            ),

            contentStack.widthAnchor.constraint(

                equalTo: scrollView.frameLayoutGuide.widthAnchor

            ),



            saveCalendarButton.leadingAnchor.constraint(

                equalTo: view.leadingAnchor,

                constant: 20

            ),

            saveCalendarButton.trailingAnchor.constraint(

                equalTo: view.trailingAnchor,

                constant: -20

            ),

            saveCalendarButton.bottomAnchor.constraint(

                equalTo: view.safeAreaLayoutGuide.bottomAnchor,

                constant: -10

            ),

            saveCalendarButton.heightAnchor.constraint(equalToConstant: 50)

        ])



        resultHeaderLabel.isHidden = true

        selectAllButton.isHidden = true

        saveCalendarButton.isHidden = true

    }



    // MARK: - 저장 완료 팝업



    private func setupCompletionView() {



        completionView.backgroundColor = .secondarySystemBackground

        completionView.layer.cornerRadius = 20

        completionView.layer.shadowColor = UIColor.black.cgColor

        completionView.layer.shadowOpacity = 0.15

        completionView.layer.shadowRadius = 15

        completionView.layer.shadowOffset = CGSize(width: 0, height: 5)

        completionView.alpha = 0

        completionView.isHidden = true



        completionIcon.image = UIImage(systemName: "checkmark.circle.fill")

        completionIcon.tintColor = .systemGreen

        completionIcon.contentMode = .scaleAspectFit



        completionLabel.text = "캘린더에 추가되었습니다"

        completionLabel.font = .boldSystemFont(ofSize: 16)

        completionLabel.textAlignment = .center

        completionLabel.textColor = .label



        view.addSubview(completionView)

        completionView.addSubview(completionIcon)

        completionView.addSubview(completionLabel)



        completionView.translatesAutoresizingMaskIntoConstraints = false

        completionIcon.translatesAutoresizingMaskIntoConstraints = false

        completionLabel.translatesAutoresizingMaskIntoConstraints = false



        NSLayoutConstraint.activate([



            completionView.centerXAnchor.constraint(

                equalTo: view.centerXAnchor

            ),

            completionView.centerYAnchor.constraint(

                equalTo: view.centerYAnchor

            ),

            completionView.widthAnchor.constraint(equalToConstant: 230),

            completionView.heightAnchor.constraint(equalToConstant: 145),



            completionIcon.centerXAnchor.constraint(

                equalTo: completionView.centerXAnchor

            ),

            completionIcon.topAnchor.constraint(

                equalTo: completionView.topAnchor,

                constant: 25

            ),

            completionIcon.widthAnchor.constraint(equalToConstant: 48),

            completionIcon.heightAnchor.constraint(equalToConstant: 48),



            completionLabel.topAnchor.constraint(

                equalTo: completionIcon.bottomAnchor,

                constant: 12

            ),

            completionLabel.leadingAnchor.constraint(

                equalTo: completionView.leadingAnchor,

                constant: 10

            ),

            completionLabel.trailingAnchor.constraint(

                equalTo: completionView.trailingAnchor,

                constant: -10

            )

        ])

    }



    @MainActor

    private func showCompletionPopup(savedCount: Int) {



        guard savedCount > 0 else { return }



        completionLabel.text = "\(savedCount)개 일정이 추가되었습니다"



        completionView.isHidden = false

        completionView.alpha = 0

        completionView.transform = CGAffineTransform(scaleX: 0.85, y: 0.85)



        UIView.animate(withDuration: 0.2) {

            self.completionView.alpha = 1

            self.completionView.transform = .identity

        }



        // 완료 표시 후 공유 화면 자동 종료

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {



            self.extensionContext?.completeRequest(

                returningItems: [],

                completionHandler: nil

            )

        }

    }



    // MARK: - 로딩 화면



    @MainActor

    private func showLoading(_ message: String) {



        statusLabel.text = message

        statusLabel.isHidden = false



        loadingIndicator.isHidden = false

        loadingIndicator.startAnimating()



        scrollView.isHidden = true

        saveCalendarButton.isHidden = true

    }



    @MainActor

    private func hideLoading() {



        loadingIndicator.stopAnimating()

        loadingIndicator.isHidden = true

        statusLabel.isHidden = true

    }



    // MARK: - 이미지 불러오기



    private func loadSharedImage() {



        guard let items = extensionContext?.inputItems as? [NSExtensionItem] else {

            statusLabel.text = "전달된 이미지를 찾을 수 없습니다."

            loadingIndicator.stopAnimating()

            return

        }



        for item in items {



            guard let attachments = item.attachments else {

                continue

            }



            for provider in attachments {



                guard provider.hasItemConformingToTypeIdentifier(

                    UTType.image.identifier

                ) else {

                    continue

                }



                provider.loadObject(ofClass: UIImage.self) { [weak self] object, error in



                    DispatchQueue.main.async {



                        guard let self = self else { return }



                        guard let image = object as? UIImage else {

                            self.statusLabel.text = "이미지를 불러오지 못했습니다."

                            self.loadingIndicator.stopAnimating()

                            print("이미지 로딩 오류:", error?.localizedDescription ?? "알 수 없는 오류")

                            return

                        }



                        self.sharedImage = image



                        self.showLoading(

                            "이미지를 받았습니다.\n글자를 추출하고 있습니다."

                        )



                        self.performOCR()

                    }

                }



                return

            }

        }



        statusLabel.text = "공유된 이미지가 없습니다."

        loadingIndicator.stopAnimating()

    }



    // MARK: - OCR



    private func performOCR() {



        guard !isRecognizing else { return }



        guard let cgImage = sharedImage?.cgImage else {

            statusLabel.text = "이미지 변환에 실패했습니다."

            loadingIndicator.stopAnimating()

            return

        }



        isRecognizing = true



        DispatchQueue.main.async {

            self.showLoading("이미지의 글자를 추출하고 있습니다...")

        }



        DispatchQueue.global(qos: .userInitiated).async {



            do {



                let request = VNRecognizeTextRequest()

                request.recognitionLevel = .accurate

                request.recognitionLanguages = ["ko-KR", "en-US"]

                request.usesLanguageCorrection = true

                request.minimumTextHeight = 0.003



                let handler = VNImageRequestHandler(

                    cgImage: cgImage,

                    options: [:]

                )



                try handler.perform([request])



                let observations = request.results ?? []



                let sortedObservations = observations.sorted {

                    $0.boundingBox.midY > $1.boundingBox.midY

                }



                let recognizedLines = sortedObservations.compactMap {

                    observation -> String? in

                    observation.topCandidates(1).first?.string

                }



                let result = recognizedLines.joined(separator: "\n")



                DispatchQueue.main.async {



                    self.isRecognizing = false



                    if result.isEmpty {

                        self.statusLabel.text = "이미지에서 글자를 찾지 못했습니다."

                        self.loadingIndicator.stopAnimating()

                    } else {

                        self.showLoading("OCR 완료.\nAI가 일정을 분석하고 있습니다...")



                        Task {

                            await self.analyzeWithAI(ocrText: result)

                        }

                    }

                }



            } catch {



                DispatchQueue.main.async {

                    self.isRecognizing = false

                    self.statusLabel.text = "OCR 오류: \(error.localizedDescription)"

                    self.loadingIndicator.stopAnimating()

                }

            }

        }

    }



    // MARK: - AI 분석



    @available(iOS 26.0, *)

    @MainActor

    private func analyzeWithAI(ocrText: String) async {



        guard !isAnalyzing else { return }



        isAnalyzing = true

        showLoading("AI가 일정 정보를 분석하고 있습니다...")



        switch SystemLanguageModel.default.availability {



        case .available:

            break



        case .unavailable(let reason):

            isAnalyzing = false

            loadingIndicator.stopAnimating()

            statusLabel.text = """

            현재 온디바이스 AI를 사용할 수 없습니다.



            이유: \(reason)

            """

            return



        @unknown default:

            isAnalyzing = false

            loadingIndicator.stopAnimating()

            statusLabel.text = "AI 모델 상태를 확인할 수 없습니다."

            return

        }



        do {



            let session = LanguageModelSession()



            let analysis = try await withThrowingTaskGroup(

                of: ScreenmateAnalysis.self

            ) { group in



                group.addTask {



                    let response = try await session.respond(

                        generating: ScreenmateAnalysis.self

                    ) {

                        """

                        너는 SCREENMATE의 일정 분석 AI다.



                        다음 OCR 텍스트에서 실제 일정만 추출하라.



                        [OCR 텍스트]

                        \(ocrText)



                        [분석 규칙]



                        1. 실제 일정에 해당하는 정보만 추출한다.

                        2. 날짜가 명확하게 확인되는 일정만 추출한다.

                        3. 날짜가 없는 정보는 제외한다.

                        4. 일정 제목은 간결하고 명확하게 작성한다.

                        5. 시작 날짜와 종료 날짜를 구분한다.

                        6. 하루 일정이면 시작 날짜와 종료 날짜를 동일하게 작성한다.

                        7. 종료 날짜가 없다면 빈 문자열로 작성한다.

                        8. 날짜를 임의로 추측하지 않는다.

                        9. 일정과 직접 관련된 장소만 작성한다.

                        10. 장소가 없다면 빈 문자열로 작성한다.

                        11. 같은 일정은 중복으로 추출하지 않는다.

                        12. 광고, 가격, 전화번호 등은 일정으로 만들지 않는다.

                        13. 날짜 표현은 원문에 나온 형식을 최대한 유지한다.
                        14. 각 일정의 confidence를 0~100 사이 정수로 작성한다.
                        15. confidence는 OCR 원문에서 제목·날짜·장소가 얼마나 명확하게 확인되는지에 대한 AI의 주관적 신뢰도 점수다.
                        16. 실제 정답 확률이나 검증된 정확도로 표현하지 않는다.
                        17. 근거가 불분명하거나 OCR이 흐리면 낮은 점수를 부여한다.



                        결과는 한국어로 작성하라.

                        """

                    }



                    return response.content

                }



                group.addTask {

                    try await Task.sleep(nanoseconds: 30_000_000_000)

                    throw AnalysisTimeoutError()

                }



                guard let result = try await group.next() else {

                    throw AnalysisTimeoutError()

                }



                group.cancelAll()

                return result

            }



            let validItems = analysis.items.filter {



                !$0.startDate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||

                !$0.endDate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

            }



            analyzedItems = validItems

            selectedIndices.removeAll()

            savedIndices.removeAll()



            isAnalyzing = false



            if validItems.isEmpty {



                loadingIndicator.stopAnimating()

                statusLabel.isHidden = false

                statusLabel.text = "날짜가 확인되는 일정이 없습니다."



                scrollView.isHidden = true

                resultHeaderLabel.isHidden = true

                selectAllButton.isHidden = true

                saveCalendarButton.isHidden = true



            } else {



                hideLoading()



                resultHeaderLabel.text = "\(validItems.count)개의 일정을 찾았습니다. 원하는 일정을 선택하세요."



                scrollView.isHidden = false

                resultHeaderLabel.isHidden = false

                selectAllButton.isHidden = false

                saveCalendarButton.isHidden = false



                displayScheduleItems()

                updateSelectionUI()

            }



        } catch {



            isAnalyzing = false

            loadingIndicator.stopAnimating()

            statusLabel.isHidden = false



            if error is AnalysisTimeoutError {

                statusLabel.text = "AI 분석 시간이 초과되었습니다. 다시 시도해 주세요."

            } else {

                statusLabel.text = "AI 분석에 실패했습니다: \(error.localizedDescription)"

            }



            scrollView.isHidden = true

            saveCalendarButton.isHidden = true

        }

    }



    // MARK: - 일정 목록



    @available(iOS 26.0, *)
    @MainActor
    private func displayScheduleItems() {
        // 기존 일정 카드와 알림 행을 제거하고 컴팩트한 구조로 다시 구성
        for arrangedSubview in contentStack.arrangedSubviews {
            if arrangedSubview !== resultHeaderLabel {
                contentStack.removeArrangedSubview(arrangedSubview)
                arrangedSubview.removeFromSuperview()
            }
        }

        scheduleButtons.removeAll()

        // 상단: 전체 선택 + 기본 알림을 한 줄에 배치
        let defaultButton = makeReminderIconButton(
            title: "",
            subtitle: shortReminderTitle(defaultReminderTitle()),
            isDefault: true,
            action: { [weak self] in self?.presentReminderMenu(for: nil) }
        )

        let headerRow = UIStackView(arrangedSubviews: [selectAllButton, UIView(), defaultButton])
        headerRow.axis = .horizontal
        headerRow.alignment = .center
        headerRow.distribution = .fill
        headerRow.spacing = 8
        selectAllButton.contentHorizontalAlignment = .left
        selectAllButton.setContentHuggingPriority(.required, for: .horizontal)
        selectAllButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        defaultButton.setContentHuggingPriority(.required, for: .horizontal)
        defaultButton.widthAnchor.constraint(equalToConstant: 104).isActive = true
        defaultButton.heightAnchor.constraint(equalToConstant: 48).isActive = true
        headerRow.heightAnchor.constraint(equalToConstant: 50).isActive = true
        contentStack.addArrangedSubview(headerRow)

        // 일정 카드 오른쪽에 알림 아이콘을 붙임. 별도 알림 행은 만들지 않음.
        for (index, item) in analyzedItems.enumerated() {
            let card = createScheduleButton(item: item, index: index)
            let reminderButton = makeReminderIconButton(
                title: "",
                subtitle: "",
                isDefault: false,
                action: { [weak self] in self?.presentReminderMenu(for: index) }
            )
            reminderButton.widthAnchor.constraint(equalToConstant: 48).isActive = true
            reminderButton.heightAnchor.constraint(equalToConstant: 54).isActive = true

            let cardRow = UIStackView(arrangedSubviews: [card, reminderButton])
            cardRow.axis = .horizontal
            cardRow.alignment = .center
            cardRow.distribution = .fill
            cardRow.spacing = 7
            contentStack.addArrangedSubview(cardRow)
        }
    }

    private func makeReminderIconButton(
        title: String,
        subtitle: String,
        isDefault: Bool,
        action: @escaping () -> Void
    ) -> UIButton {
        let button = UIButton(type: .system)
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: isDefault ? "bell" : "bell.badge")
        // 개별 일정은 글자 없이 종 아이콘만 표시하고,
        // 기본 알림은 현재 설정 시각만 아이콘 아래에 표시한다.
        configuration.title = ""
        configuration.subtitle = isDefault ? subtitle : ""
        configuration.imagePlacement = .top
        configuration.imagePadding = 2
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 3, bottom: 4, trailing: 3)
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var updated = attributes
            updated.font = .systemFont(ofSize: isDefault ? 11 : 9, weight: .medium)
            return updated
        }
        configuration.subtitleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var updated = attributes
            updated.font = .systemFont(ofSize: 8, weight: .regular)
            updated.foregroundColor = .secondaryLabel
            return updated
        }
        button.configuration = configuration
        button.backgroundColor = .secondarySystemBackground
        button.layer.cornerRadius = 9
        button.tintColor = .secondaryLabel
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    private func shortReminderTitle(_ title: String) -> String {
        switch title {
        case "하루 전 오전 8:00": return "전날 8시"
        case "하루 전 자정 12:00": return "전날 0시"
        case "당일 오전 8:00": return "당일 8시"
        case "알림 없음": return "끔"
        case "기본 설정 사용": return "기본"
        default: return title
        }
    }

    private func defaultReminderTitle() -> String {
        reminderPresetTitle(defaultReminderPreset, customDate: defaultCustomReminderDate)
    }

    private func reminderTitle(for index: Int) -> String {
        guard let preset = reminderOverrides[index] else {
            return "기본 설정 사용 · \(defaultReminderTitle())"
        }
        return reminderPresetTitle(preset, customDate: customReminderDates[index])
    }

    private func reminderPresetTitle(_ preset: Int, customDate: Date?) -> String {
        switch preset {
        case -1: return "알림 없음"
        case 1: return "하루 전 오전 8:00"
        case 2: return "하루 전 자정 12:00"
        case 3: return "당일 오전 8:00"
        case 4:
            guard let date = customDate else { return "직접 수정" }
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "ko_KR")
            formatter.dateFormat = "M월 d일 a h:mm"
            return formatter.string(from: date)
        default: return "기본 설정 사용"
        }
    }

    private func presentReminderMenu(for index: Int?) {
        let alert = UIAlertController(
            title: index == nil ? "기본 알림 설정" : "일정 알림 설정",
            message: "알림을 받을 시점을 선택하세요.",
            preferredStyle: .actionSheet
        )

        if let index {
            alert.addAction(UIAlertAction(title: "기본 설정 사용", style: .default) { [weak self] _ in
                self?.reminderOverrides.removeValue(forKey: index)
                self?.customReminderDates.removeValue(forKey: index)
                self?.displayScheduleItems()
            })
        }

        let choices: [(String, Int)] = [
            ("하루 전 오전 8:00", 1),
            ("하루 전 자정 12:00", 2),
            ("당일 오전 8:00", 3),
            ("알림 없음", -1)
        ]

        for (title, preset) in choices {
            alert.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                guard let self else { return }
                if let index {
                    self.reminderOverrides[index] = preset
                    self.customReminderDates.removeValue(forKey: index)
                } else {
                    self.defaultReminderPreset = preset
                    self.defaultCustomReminderDate = nil
                }
                self.displayScheduleItems()
            })
        }

        alert.addAction(UIAlertAction(title: "직접 수정", style: .default) { [weak self] _ in
            self?.presentCustomReminderPicker(for: index)
        })
        alert.addAction(UIAlertAction(title: "취소", style: .cancel))

        if let popover = alert.popoverPresentationController {
            popover.sourceView = view
            popover.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.maxY - 80, width: 1, height: 1)
        }
        present(alert, animated: true)
    }

    private func presentCustomReminderPicker(for index: Int?) {
        let pickerController = ReminderDatePickerViewController(
            initialDate: index.flatMap { customReminderDates[$0] } ?? defaultCustomReminderDate ?? Date()
        ) { [weak self] selectedDate in
            guard let self else { return }
            if let index {
                self.reminderOverrides[index] = 4
                self.customReminderDates[index] = selectedDate
            } else {
                self.defaultReminderPreset = 4
                self.defaultCustomReminderDate = selectedDate
            }
            self.displayScheduleItems()
        }
        pickerController.modalPresentationStyle = .pageSheet
        present(pickerController, animated: true)
    }

    private func reminderDate(for index: Int, eventDay: Date) -> Date? {
        let preset = reminderOverrides[index] ?? defaultReminderPreset
        let customDate = reminderOverrides[index] == 4
            ? customReminderDates[index]
            : (reminderOverrides[index] == nil && defaultReminderPreset == 4
                ? defaultCustomReminderDate : nil)

        switch preset {
        case -1:
            return nil
        case 1:
            let day = Calendar.current.date(byAdding: .day, value: -1, to: eventDay) ?? eventDay
            return Calendar.current.date(bySettingHour: 8, minute: 0, second: 0, of: day)
        case 2:
            let day = Calendar.current.date(byAdding: .day, value: -1, to: eventDay) ?? eventDay
            return Calendar.current.date(bySettingHour: 0, minute: 0, second: 0, of: day)
        case 3:
            return Calendar.current.date(bySettingHour: 8, minute: 0, second: 0, of: eventDay)
        case 4:
            return customDate
        default:
            return nil
        }
    }

    // MARK: - 일정 카드



    @available(iOS 26.0, *)

    private func createScheduleButton(

        item: ScreenmateItem,

        index: Int

    ) -> UIButton {



        let button = UIButton(type: .custom)



        button.tag = index

        button.layer.cornerRadius = 12

        button.layer.borderWidth = 1.5

        button.clipsToBounds = true

        button.contentHorizontalAlignment = .fill

        button.contentVerticalAlignment = .fill

        button.adjustsImageWhenHighlighted = false

        button.showsTouchWhenHighlighted = false

        button.isOpaque = true

        button.alpha = 1.0

        button.tag = index

        button.accessibilityLabel = item.title

        button.isAccessibilityElement = true



        button.addTarget(

            self,

            action: #selector(toggleScheduleSelection(_:)),

            for: .touchUpInside

        )



        let titleLabel = UILabel()
        titleLabel.font = .boldSystemFont(ofSize: 16)
        titleLabel.numberOfLines = 0
        titleLabel.text = item.title.isEmpty ? "새 일정" : item.title
        titleLabel.tag = 2002
        titleLabel.isUserInteractionEnabled = false

        let confidenceColor: UIColor = item.confidence >= 80 ? .systemGreen : (item.confidence >= 50 ? .systemOrange : .systemRed)

        let confidenceIcon = UIImageView(image: UIImage(systemName: "sparkles"))
        confidenceIcon.tintColor = confidenceColor
        confidenceIcon.contentMode = .scaleAspectFit
        confidenceIcon.widthAnchor.constraint(equalToConstant: 11).isActive = true
        confidenceIcon.heightAnchor.constraint(equalToConstant: 11).isActive = true
        confidenceIcon.tag = 2006

        let confidenceLabel = UILabel()
        confidenceLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        confidenceLabel.text = "\(min(100, max(0, item.confidence)))%"
        confidenceLabel.textColor = confidenceColor
        confidenceLabel.tag = 2005
        confidenceLabel.setContentHuggingPriority(.required, for: .horizontal)
        confidenceLabel.isUserInteractionEnabled = false

        let confidenceBadge = UIStackView(arrangedSubviews: [confidenceIcon, confidenceLabel])
        confidenceBadge.axis = .horizontal
        confidenceBadge.alignment = .center
        confidenceBadge.spacing = 3
        confidenceBadge.setContentHuggingPriority(.required, for: .horizontal)
        confidenceBadge.isUserInteractionEnabled = false

        let titleRow = UIStackView(arrangedSubviews: [titleLabel, confidenceBadge])
        titleRow.axis = .horizontal
        titleRow.alignment = .firstBaseline
        titleRow.spacing = 7

        let startDate = item.startDate.isEmpty ? "날짜 확인 필요" : item.startDate

        let endDate = item.endDate.isEmpty ? startDate : item.endDate



        let dateLabel = UILabel()

        dateLabel.font = .systemFont(ofSize: 13)

        dateLabel.text = "\(startDate) ~ \(endDate)"

        dateLabel.tag = 2003

        dateLabel.isUserInteractionEnabled = false



        let placeLabel = UILabel()

        placeLabel.font = .systemFont(ofSize: 13)

        placeLabel.numberOfLines = 0



        let place = item.placeCandidate.isEmpty

            ? "장소 정보 없음"

            : item.placeCandidate



        placeLabel.text = "장소: \(place)"

        placeLabel.tag = 2004

        placeLabel.isUserInteractionEnabled = false



        let textStack = UIStackView(
            arrangedSubviews: [
                titleRow,
                dateLabel,
                placeLabel
            ]
        )



        textStack.axis = .vertical

        textStack.spacing = 6

        textStack.isUserInteractionEnabled = false



        let checkImageView = UIImageView(

            image: UIImage(systemName: "checkmark.circle.fill")

        )



        checkImageView.contentMode = .scaleAspectFit

        checkImageView.isHidden = true

        checkImageView.tag = 2001

        checkImageView.isUserInteractionEnabled = false



        button.addSubview(textStack)

        button.addSubview(checkImageView)



        textStack.translatesAutoresizingMaskIntoConstraints = false

        checkImageView.translatesAutoresizingMaskIntoConstraints = false



        NSLayoutConstraint.activate([



            textStack.leadingAnchor.constraint(

                equalTo: button.leadingAnchor,

                constant: 14

            ),

            textStack.trailingAnchor.constraint(

                equalTo: checkImageView.leadingAnchor,

                constant: -10

            ),

            textStack.topAnchor.constraint(

                equalTo: button.topAnchor,

                constant: 14

            ),

            textStack.bottomAnchor.constraint(

                equalTo: button.bottomAnchor,

                constant: -14

            ),



            checkImageView.trailingAnchor.constraint(

                equalTo: button.trailingAnchor,

                constant: -14

            ),

            checkImageView.topAnchor.constraint(

                equalTo: button.topAnchor,

                constant: 14

            ),

            checkImageView.widthAnchor.constraint(equalToConstant: 22),

            checkImageView.heightAnchor.constraint(equalToConstant: 22)

        ])



        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 90).isActive = true

        button.tag = index



        scheduleButtons.append(button)



        updateScheduleButtonAppearance(

            button,

            index: index

        )



        return button

    }



    // MARK: - 일정 선택



    @objc private func toggleScheduleSelection(_ sender: UIButton) {



        let index = sender.tag



        guard analyzedItems.indices.contains(index),

              !savedIndices.contains(index),

              !isSaving else {

            return

        }



        if selectedIndices.contains(index) {

            selectedIndices.remove(index)

        } else {

            selectedIndices.insert(index)

        }



        updateSelectionUI()

    }



    // MARK: - 카드 디자인



    private func updateScheduleButtonAppearance(

        _ button: UIButton,

        index: Int

    ) {



        let isSelected = selectedIndices.contains(index)

        let isSaved = savedIndices.contains(index)



        let titleLabel = button.viewWithTag(2002) as? UILabel

        let dateLabel = button.viewWithTag(2003) as? UILabel

        let placeLabel = button.viewWithTag(2004) as? UILabel

        let confidenceLabel = button.viewWithTag(2005) as? UILabel

        let confidenceIcon = button.viewWithTag(2006) as? UIImageView

        let checkImageView = button.viewWithTag(2001) as? UIImageView



        if isSaved {



            button.backgroundColor = .systemGreen

            button.layer.borderColor = UIColor.systemGreen.cgColor



            titleLabel?.textColor = .white

            dateLabel?.textColor = .white

            placeLabel?.textColor = .white
            confidenceLabel?.textColor = .white
            confidenceIcon?.tintColor = .white



            checkImageView?.tintColor = .white

            checkImageView?.isHidden = false



        } else if isSelected {



            button.backgroundColor = .systemBlue

            button.layer.borderColor = UIColor.systemBlue.cgColor



            titleLabel?.textColor = .white

            dateLabel?.textColor = .white

            placeLabel?.textColor = .white
            confidenceLabel?.textColor = .white
            confidenceIcon?.tintColor = .white



            checkImageView?.tintColor = .white

            checkImageView?.isHidden = false



        } else {



            button.backgroundColor = .secondarySystemBackground

            button.layer.borderColor = UIColor.separator.cgColor



            titleLabel?.textColor = .label

            dateLabel?.textColor = .secondaryLabel

            placeLabel?.textColor = .secondaryLabel
            if analyzedItems.indices.contains(index) {
                let score = analyzedItems[index].confidence
                let color: UIColor = score >= 80 ? .systemGreen : (score >= 50 ? .systemOrange : .systemRed)
                confidenceLabel?.textColor = color
                confidenceIcon?.tintColor = color
            }



            checkImageView?.isHidden = true

        }



        button.alpha = 1.0

        button.isOpaque = true

        button.isEnabled = !isSaved && !isSaving

    }



    // MARK: - 전체 선택



    @objc private func toggleSelectAll() {



        guard !isSaving else { return }



        let selectableIndices = Set(

            analyzedItems.indices.filter {

                !savedIndices.contains($0)

            }

        )



        if !selectableIndices.isEmpty &&

            selectedIndices.isSuperset(of: selectableIndices) {



            selectedIndices.subtract(selectableIndices)



        } else {



            selectedIndices.formUnion(selectableIndices)

        }



        updateSelectionUI()

    }



    // MARK: - 선택 상태 갱신



    private func updateSelectionUI() {



        for index in scheduleButtons.indices {



            updateScheduleButtonAppearance(

                scheduleButtons[index],

                index: index

            )

        }



        let selectableIndices = Set(

            analyzedItems.indices.filter {

                !savedIndices.contains($0)

            }

        )



        let allSelected = !selectableIndices.isEmpty &&

            selectedIndices.isSuperset(of: selectableIndices)



        selectAllButton.setTitle(

            allSelected ? "전체 해제" : "전체 선택",

            for: .normal

        )



        saveCalendarButton.setTitle(

            "선택한 일정 \(selectedIndices.count)개 캘린더에 추가",

            for: .normal

        )



        saveCalendarButton.isEnabled =

            !selectedIndices.isEmpty && !isSaving



        saveCalendarButton.alpha =

            saveCalendarButton.isEnabled ? 1.0 : 0.5

    }



    // MARK: - 캘린더 저장



    @objc private func saveSelectedToCalendar() {
        guard !selectedIndices.isEmpty, !isSaving else { return }
        Task { @MainActor in
            await saveSelectedToCalendar()
        }
    }

    @MainActor
    private func saveSelectedToCalendar() async {
        guard !isSaving else { return }

        let indicesToSave = selectedIndices.sorted()
        guard !indicesToSave.isEmpty else { return }

        isSaving = true
        updateSelectionUI()
        showLoading("선택한 일정을 캘린더에 저장하고 있습니다...")

        do {
            // 공유 확장은 쓰기 전용 권한만 사용하며 기존 일정은 조회하지 않는다.
            let granted = try await eventStore.requestWriteOnlyAccessToEvents()
            guard granted else {
                isSaving = false
                hideLoading()
                updateSelectionUI()
                showMessage(
                    title: "캘린더 권한 필요",
                    message: "아이폰 설정에서 SCREENMATE의 캘린더 쓰기 권한을 허용해 주세요."
                )
                return
            }

            var savedCount = 0
            var successfullySavedIndices = Set<Int>()

            for index in indicesToSave {
                guard analyzedItems.indices.contains(index) else { continue }
                let item = analyzedItems[index]
                guard let startDate = parseCalendarDate(item.startDate) else { continue }

                var endDate = parseCalendarDate(item.endDate) ?? startDate
                if endDate < startDate {
                    var components = Calendar.current.dateComponents([.year, .month, .day], from: endDate)
                    components.year = (components.year ?? 0) + 1
                    if let adjustedDate = Calendar.current.date(from: components) { endDate = adjustedDate }
                }

                let event = EKEvent(eventStore: eventStore)
                event.title = item.title.isEmpty ? "새 일정" : item.title
                event.startDate = Calendar.current.startOfDay(for: startDate)
                guard let exclusiveEndDate = Calendar.current.date(
                    byAdding: .day,
                    value: 1,
                    to: Calendar.current.startOfDay(for: endDate)
                ) else { continue }
                event.endDate = exclusiveEndDate
                event.isAllDay = true

                let place = item.placeCandidate.trimmingCharacters(in: .whitespacesAndNewlines)
                event.location = place.isEmpty ? nil : place
                event.calendar = eventStore.defaultCalendarForNewEvents

                if let alarmDate = reminderDate(for: index, eventDay: event.startDate) {
                    event.addAlarm(EKAlarm(absoluteDate: alarmDate))
                }

                do {
                    try eventStore.save(event, span: .thisEvent)
                    savedCount += 1
                    successfullySavedIndices.insert(index)
                } catch {
                    print("일정 저장 오류:", error.localizedDescription)
                }
            }

            savedIndices.formUnion(successfullySavedIndices)
            selectedIndices.subtract(successfullySavedIndices)

            isSaving = false
            hideLoading()
            updateSelectionUI()

            if savedCount > 0 {
                showCompletionPopup(savedCount: savedCount)
            } else {
                showMessage(
                    title: "저장 실패",
                    message: "선택한 일정을 저장하지 못했습니다. 날짜와 캘린더 권한을 확인해 주세요."
                )
            }
        } catch {
            isSaving = false
            hideLoading()
            updateSelectionUI()
            showMessage(title: "캘린더 오류", message: error.localizedDescription)
        }
    }

    // MARK: - 날짜 변환



    private func parseCalendarDate(_ text: String) -> Date? {



        let pattern = #"(?:(\d{4})\s*[년./-]\s*)?(\d{1,2})\s*[월./-]\s*(\d{1,2})\s*일?"#



        guard let regex = try? NSRegularExpression(pattern: pattern) else {

            return nil

        }



        let range = NSRange(text.startIndex..., in: text)



        guard let match = regex.firstMatch(

            in: text,

            range: range

        ) else {

            return nil

        }



        func number(_ index: Int) -> Int? {



            guard let range = Range(match.range(at: index), in: text) else {

                return nil

            }



            return Int(text[range])

        }



        let currentYear = Calendar.current.component(

            .year,

            from: Date()

        )



        let year = number(1) ?? currentYear

        let month = number(2)

        let day = number(3)



        guard let month,

              let day,

              (1...12).contains(month),

              (1...31).contains(day) else {

            return nil

        }



        var components = DateComponents()

        components.year = year

        components.month = month

        components.day = day



        guard let date = Calendar.current.date(from: components) else {

            return nil

        }



        let verified = Calendar.current.dateComponents(

            [.year, .month, .day],

            from: date

        )



        guard verified.year == year,

              verified.month == month,

              verified.day == day else {

            return nil

        }



        return date

    }



    // MARK: - 오류 안내



    @MainActor

    private func showMessage(

        title: String,

        message: String

    ) {



        let alert = UIAlertController(

            title: title,

            message: message,

            preferredStyle: .alert

        )



        alert.addAction(

            UIAlertAction(title: "확인", style: .default)

        )



        present(alert, animated: true)

    }

}


// MARK: - 직접 알림 날짜/시간 선택 화면

private final class ReminderDatePickerViewController: UIViewController {
    private let datePicker = UIDatePicker()
    private let onSave: (Date) -> Void

    init(initialDate: Date, onSave: @escaping (Date) -> Void) {
        self.onSave = onSave
        super.init(nibName: nil, bundle: nil)
        datePicker.date = initialDate
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        title = "알림 날짜와 시간"

        datePicker.datePickerMode = .dateAndTime
        datePicker.preferredDatePickerStyle = .wheels
        datePicker.translatesAutoresizingMaskIntoConstraints = false

        let saveButton = UIButton(type: .system)
        saveButton.setTitle("적용", for: .normal)
        saveButton.titleLabel?.font = .boldSystemFont(ofSize: 16)
        saveButton.backgroundColor = .systemBlue
        saveButton.setTitleColor(.white, for: .normal)
        saveButton.layer.cornerRadius = 10
        saveButton.addTarget(self, action: #selector(saveDate), for: .touchUpInside)
        saveButton.translatesAutoresizingMaskIntoConstraints = false

        let cancelButton = UIButton(type: .system)
        cancelButton.setTitle("취소", for: .normal)
        cancelButton.addTarget(self, action: #selector(cancel), for: .touchUpInside)
        cancelButton.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(datePicker)
        view.addSubview(saveButton)
        view.addSubview(cancelButton)

        NSLayoutConstraint.activate([
            datePicker.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            datePicker.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            datePicker.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            saveButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            saveButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            saveButton.topAnchor.constraint(equalTo: datePicker.bottomAnchor, constant: 8),
            saveButton.heightAnchor.constraint(equalToConstant: 48),
            cancelButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            cancelButton.topAnchor.constraint(equalTo: saveButton.bottomAnchor, constant: 8),
            cancelButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8)
        ])
    }

    @objc private func saveDate() {
        onSave(datePicker.date)
        dismiss(animated: true)
    }

    @objc private func cancel() {
        dismiss(animated: true)
    }
}
