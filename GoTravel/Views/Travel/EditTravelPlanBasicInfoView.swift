import Foundation
import SwiftUI
import MapKit

struct EditTravelPlanBasicInfoView: View {
    // MARK: - Properties
    @Environment(\.presentationMode) var presentationMode
    @EnvironmentObject var viewModel: TravelPlanViewModel
    @EnvironmentObject var authVM: AuthViewModel
    @Environment(\.colorScheme) var colorScheme
    @ObservedObject var themeManager = ThemeManager.shared

    let plan: TravelPlan
    @State private var title: String
    @State private var destination: String
    @State private var startDate: Date
    @State private var endDate: Date
    @State private var selectedImage: UIImage?
    /// 開いたときに入っていた写真。選び直していなければ、写真は変えたことにしない（4.4.1）。
    /// 共有した旅行では、変えたことにすると名前を直しただけでも全員の写真を自分の写真に置き換えてしまう
    @State private var originalImage: UIImage?
    @State private var showImagePicker = false
    @State private var isUploading = false
    @State private var showShortenWarning = false
    /// 出発日を動かしたとき、予定をどう扱うかの確認
    @State private var showShiftChoice = false
    @State private var pendingShift: TravelPlan.ScheduleShift?
    @State private var destinationCoordinate: (latitude: Double, longitude: Double)?
    @State private var destinationSearchTask: Task<Void, Never>?
    /// 行き先の候補（3.4）。押して選べる
    @StateObject private var destinationSuggestions = DestinationSuggestions()
    /// 行き先として入っている場所の名前（「パリ（フランス）」）。合っているか確かめられるように出す
    @State private var destinationLabel: String?
    /// 候補から選んだ行き先の名前。打ち直すまでは、自動の検索で上書きしない
    @State private var pickedDestination: String?

    // MARK: - Initialization
    init(plan: TravelPlan) {
        self.plan = plan
        _title = State(initialValue: plan.title)
        _destination = State(initialValue: plan.destination)
        _startDate = State(initialValue: plan.startDate)
        _endDate = State(initialValue: plan.endDate)

        if let latitude = plan.latitude, let longitude = plan.longitude {
            _destinationCoordinate = State(initialValue: (latitude, longitude))
        }

        if let localImageFileName = plan.localImageFileName,
           let image = FileManager.documentsImage(named: localImageFileName) {
            _selectedImage = State(initialValue: image)
            _originalImage = State(initialValue: image)
        }
    }

    // MARK: - Computed Properties
    private var isFormValid: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty &&
        !destination.trimmingCharacters(in: .whitespaces).isEmpty &&
        startDate <= endDate
    }

    private var normalizedEndDate: Date {
        endDate < startDate ? startDate : endDate
    }

    private var travelColor: Color {
        switch themeManager.currentTheme.type {
        case .whiteBlack: return Color.black
        default: return themeManager.currentTheme.primary
        }
    }

    private var textColor: Color {
        colorScheme == .dark ? themeManager.currentTheme.accent2 : themeManager.currentTheme.accent1
    }

    private var fieldBg: Color {
        colorScheme == .dark ? themeManager.currentTheme.backgroundDark : themeManager.currentTheme.backgroundLight
    }

    private var bgGradient: some View {
        LinearGradient(
            gradient: Gradient(colors: colorScheme == .dark
                ? [themeManager.currentTheme.backgroundDark, themeManager.currentTheme.secondaryBackgroundDark]
                : [themeManager.currentTheme.backgroundLight, themeManager.currentTheme.secondaryBackgroundLight]),
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }

    // MARK: - Body
    var body: some View {
        // iPad・Mac の広い画面では、入力欄を読みやすい幅にそろえる（iPhone では何もしない）
        editorBody.readableFormWidth()
    }

    @ViewBuilder private var editorBody: some View {
        ZStack {
            bgGradient

            VStack(spacing: 0) {
                headerView

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        coverImageSection
                            .padding(.bottom, 6)
                        // 未購入のときだけ出る
                        DeviceOnlyPhotoNote()
                            .padding(.bottom, 6)
                        titleSection
                        destinationSection
                        dateSection
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 20)
                    .padding(.bottom, 40)
                }

                saveButton
            }
        }
        .navigationBarHidden(true)
        .sheet(isPresented: $showImagePicker) {
            ImageCropPickerView(image: $selectedImage, aspectRatio: 1.0)
        }
        .confirmationDialog("出発日が変わります", isPresented: $showShiftChoice, titleVisibility: .visible) {
            Button("予定の日付はそのまま") {
                pendingShift = .keepDates
                continueSaveAfterShiftChoice()
            }
            Button("予定も日程に合わせてずらす") {
                pendingShift = .keepDayNumbers
                continueSaveAfterShiftChoice()
            }
            Button("キャンセル", role: .cancel) { }
        } message: {
            Text("入れてある予定をどう扱いますか。\n\n「日付はそのまま」だと、12/25 に入れた予定は 12/25 に残ります。\n「日程に合わせてずらす」だと、2日目の予定は新しい2日目に移ります。")
        }
        .alert("旅行の日数が減ります", isPresented: $showShortenWarning) {
            Button("キャンセル", role: .cancel) { }
            Button("このまま保存") { performSave() }
        } message: {
            Text(leavingRangeMessage)
        }
    }

    // MARK: - Header
    private var headerView: some View {
        HStack {
            Button(action: { presentationMode.wrappedValue.dismiss() }) {
                Image(systemName: "xmark")
                    .foregroundColor(textColor)
                    .imageScale(.medium)
                    .padding(8)
                    .background(textColor.opacity(0.1))
                    .clipShape(Circle())
            }

            Spacer()

            Text("基本情報を編集")
                .font(.headline)
                .foregroundColor(textColor)

            Spacer()

            Color.clear.frame(width: 36, height: 36)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(travelColor.opacity(0.15))
    }

    // MARK: - Cover Image Section
    private var coverImageSection: some View {
        ZStack(alignment: .bottom) {
            if let image = selectedImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: 200)
                    .clipped()
            } else {
                LinearGradient(
                    gradient: Gradient(colors: [travelColor.opacity(0.7), travelColor.opacity(0.4)]),
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .frame(height: 200)
                .overlay(
                    Image(systemName: "airplane")
                        .font(.system(size: 60))
                        .foregroundColor(.white.opacity(0.25))
                )
            }

            LinearGradient(
                gradient: Gradient(colors: [.clear, .black.opacity(0.4)]),
                startPoint: .center,
                endPoint: .bottom
            )
            .frame(height: 200)

            HStack {
                if selectedImage != nil {
                    Button(action: { selectedImage = nil }) {
                        Label("削除", systemImage: "trash")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(.ultraThinMaterial)
                            .clipShape(Capsule())
                    }
                }
                Spacer()
                Button(action: { showImagePicker = true }) {
                    Label(selectedImage == nil ? String(localized: "写真を追加") : String(localized: "写真を変更"), systemImage: "camera.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(.ultraThinMaterial)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.3), lineWidth: 1))
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 12)
        }
        .cornerRadius(20)
        .shadow(color: travelColor.opacity(0.2), radius: 10, x: 0, y: 5)
    }

    // MARK: - Title Section
    private var titleSection: some View {
        sectionCard {
            VStack(alignment: .leading, spacing: 10) {
                sectionLabel(String(localized: "タイトル"), icon: "pencil")
                TextField("例：夏の北海道旅行", text: $title)
                    .font(.body)
                    .foregroundColor(textColor)
                    .padding(14)
                    .background(fieldBg)
                    .cornerRadius(AppRadius.medium)
                    .overlay(
                        RoundedRectangle(cornerRadius: AppRadius.medium)
                            .stroke(title.isEmpty ? themeManager.currentTheme.error.opacity(0.5) : travelColor.opacity(0.3), lineWidth: 1.5)
                    )
            }
        }
    }

    // MARK: - Destination Section
    private var destinationSection: some View {
        sectionCard {
            VStack(alignment: .leading, spacing: 10) {
                sectionLabel(String(localized: "目的地"), icon: "mappin.circle.fill")
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 12) {
                        Image(systemName: "mappin.circle.fill")
                            .foregroundColor(travelColor)
                        TextField("北海道、東京、大阪…", text: $destination)
                            .font(.body)
                            .foregroundColor(textColor)
                            .onChange(of: destination) { _, newValue in
                                destinationChanged(newValue)
                            }
                            // 座標が空のまま保存されている計画は、開いた時点で引き直す。
                            // 目的地の文字を変えないと検索しないので、同じ「沖縄」のまま
                            // 保存しても直らなかった
                            .task {
                                if let coordinate = destinationCoordinate {
                                    // 今の行き先がどこを指しているかを出す（違う場所になっていないか確かめられるように）
                                    destinationLabel = await DestinationGeocoder.label(
                                        of: CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude))
                                } else {
                                    searchLocationCoordinate(for: destination)
                                }
                            }
                    }
                    .padding(14)
                    .background(fieldBg)
                    .cornerRadius(AppRadius.medium)
                    .overlay(
                        RoundedRectangle(cornerRadius: AppRadius.medium)
                            .stroke(destination.isEmpty ? themeManager.currentTheme.error.opacity(0.5) : travelColor.opacity(0.3), lineWidth: 1.5)
                    )

                    // 候補（3.4）。国・地域つきで並べ、押して選べる
                    DestinationSuggestionList(
                        results: destinationSuggestions.results,
                        tint: travelColor,
                        textColor: textColor,
                        secondaryText: themeManager.currentTheme.secondaryText,
                        background: fieldBg,
                        onPick: pickDestination
                    )

                    if destinationCoordinate != nil, !destination.isEmpty, let destinationLabel {
                        DestinationFoundLabel(label: destinationLabel, isPicked: pickedDestination == destination,
                                              tint: travelColor, secondaryText: themeManager.currentTheme.secondaryText)
                            .padding(.horizontal, 4)
                    }
                }
            }
        }
    }

    // MARK: - Date Section
    private var dateSection: some View {
        sectionCard {
            VStack(alignment: .leading, spacing: 10) {
                sectionLabel(String(localized: "日程"), icon: "calendar")
                VStack(spacing: 8) {
                    dateRow(String(localized: "出発日"), icon: "airplane.departure", date: $startDate)
                    dateRow(String(localized: "帰宅日"), icon: "airplane.arrival", date: $endDate)

                    if endDate < startDate {
                        Label("帰宅日は出発日以降にしてください", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundColor(themeManager.currentTheme.error)
                            .padding(.top, 2)
                    } else {
                        let nights = Calendar.current.dayDifference(from: startDate, to: endDate)
                        if nights > 0 {
                            HStack(spacing: 6) {
                                Image(systemName: "moon.stars.fill")
                                    .foregroundColor(travelColor)
                                Text("\(nights)泊\(nights + 1)日")
                                    .font(.caption)
                                    .foregroundColor(travelColor)
                            }
                            .padding(.horizontal, 4)
                        }
                    }
                }
            }
        }
    }

    private func dateRow(_ label: String, icon: String, date: Binding<Date>) -> some View {
        HStack {
            Image(systemName: icon)
                .foregroundColor(travelColor.opacity(0.8))
                .frame(width: 24)
            Text(label)
                .font(.subheadline)
                .foregroundColor(textColor)
            Spacer()
            DatePicker("", selection: date, displayedComponents: .date)
                .colorMultiply(travelColor)
                .datePickerStyle(.compact)
                .labelsHidden()
        }
        .padding(14)
        .background(fieldBg)
        .cornerRadius(AppRadius.medium)
    }

    // MARK: - Save Button
    private var saveButton: some View {
        Button(action: saveTravelPlan) {
            HStack(spacing: 6) {
                if isUploading {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    Text("保存中...")
                } else {
                    Image(systemName: "checkmark.circle.fill")
                    Text("保存")
                }
            }
            .font(.headline.weight(.bold))
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.large)
                    .fill(isFormValid ? travelColor : themeManager.currentTheme.secondaryText)
                    .shadow(color: travelColor.opacity(0.4), radius: 8, x: 0, y: 4)
            )
            .animation(.easeInOut(duration: 0.2), value: isFormValid)
        }
        .disabled(!isFormValid || isUploading)
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 32)
        .background(.ultraThinMaterial)
    }

    // MARK: - Helper Views
    /// 1区切り。
    ///
    /// 以前はセクションごとに影付きのカードを敷いていたが、中の入力欄も箱を持つため
    /// 箱が二重になっていた。面を塗るのはやめて薄い区切り線だけにする。
    /// スケジュールの追加・編集画面と同じ組み
    private func sectionCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 16)

            Rectangle()
                .fill(themeManager.currentTheme.secondaryText.opacity(0.15))
                .frame(height: 1)
        }
    }

    private func sectionLabel(_ text: String, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundColor(travelColor)
            Text(text)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(textColor)
        }
    }

    // MARK: - Actions

    /// 縮めたことで旅行期間から外れる日程（予定が入っているものだけ）
    private var daysLeavingRange: [DaySchedule] {
        let days = Calendar.current.dayDifference(from: startDate, to: normalizedEndDate)
        return plan.daySchedulesOutOfRange(forDayCount: max(days + 1, 1))
    }

    private var leavingRangeMessage: String {
        let dayList = daysLeavingRange.map { "Day \($0.dayNumber)" }.joined(separator: "・")
        let count = daySLeavingItemCount
        return String(localized: "\(dayList) に入れた予定\(count)件が旅行期間の外になるため、表示されなくなります。\n\n予定は消えません。日数を元に戻せばまた表示されます。")
    }

    private var daySLeavingItemCount: Int {
        daysLeavingRange.reduce(0) { $0 + $1.scheduleItems.count }
    }

    /// 出発日を動かすと、予定を「日付のまま」にするか「◯日目のまま」に
    /// するかで結果が変わる。**どちらが正しいかはアプリには決められない。**
    /// 予定が入っているときだけ聞く
    private var needsShiftChoice: Bool {
        guard !Calendar.current.isDate(startDate, inSameDayAs: plan.startDate) else { return false }
        return plan.daySchedules.contains { !$0.scheduleItems.isEmpty }
    }

    /// 日数を縮めると、範囲外の日の予定が画面から消える。
    /// 黙って消えると気付けないので、保存前に知らせる
    private func saveTravelPlan() {
        if needsShiftChoice {
            showShiftChoice = true
        } else if daysLeavingRange.isEmpty {
            performSave()
        } else {
            showShortenWarning = true
        }
    }

    /// 予定の扱いを選んでもらったあと、日数が減る確認へ進む
    private func continueSaveAfterShiftChoice() {
        if daysLeavingRange.isEmpty {
            performSave()
        } else {
            showShortenWarning = true
        }
    }

    private func performSave() {
        isUploading = true

        Task { @MainActor in
            await settleDestinationCoordinate()
            if let image = selectedImage {
                handleImageSave(image)
            } else {
                handleNoImageSave()
            }
        }
    }

    private func handleImageSave(_ image: UIImage) {
        if image === originalImage {
            saveUpdatedPlan(with: plan.localImageFileName)
        } else {
            saveNewImage(image)
        }
    }

    private func saveNewImage(_ image: UIImage) {
        guard let imageData = image.storedPhotoData() else {
            saveUpdatedPlan(with: plan.localImageFileName)
            return
        }

        let fileName = "travel_plan_\(UUID().uuidString).jpg"

        do {
            try FileManager.saveImageDataToDocuments(data: imageData, named: fileName)
            deleteOldImageIfExists()
            saveUpdatedPlan(with: fileName)
        } catch {
            saveUpdatedPlan(with: plan.localImageFileName)
        }
    }

    private func handleNoImageSave() {
        deleteOldImageIfExists()
        saveUpdatedPlan(with: nil)
    }

    private func deleteOldImageIfExists() {
        if let oldFileName = plan.localImageFileName {
            try? FileManager.removeDocumentFile(named: oldFileName)
        }
    }

    private func saveUpdatedPlan(with fileName: String?) {
        let shift = pendingShift ?? .keepDayNumbers
        var updatedPlan = plan
        updatedPlan.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        updatedPlan.destination = destination.trimmingCharacters(in: .whitespacesAndNewlines)
        updatedPlan.latitude = destinationCoordinate?.latitude
        updatedPlan.longitude = destinationCoordinate?.longitude
        // 置き直しの判断に、変更前の出発日が要る
        let previousStartDate = plan.startDate

        updatedPlan.startDate = startDate
        updatedPlan.endDate = normalizedEndDate
        updatedPlan.localImageFileName = fileName
        // 予定をどの日に置くか決め直す。
        // 旅行ごとずらしたなら日番号のまま、期間の長さが変わったなら
        // 予定の日付のほうを守る（出発日を1日早めただけでホテルが動かないように）
        updatedPlan.realignDaySchedules(previousStartDate: previousStartDate, shift: shift)

        if let userId = authVM.userId {
            viewModel.update(updatedPlan, userId: userId, image: selectedImage === originalImage ? nil : selectedImage)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            isUploading = false
            presentationMode.wrappedValue.dismiss()
        }
    }

    // MARK: - Location Search

    /// 行き先の文字が変わったとき。候補を出し直し、自動でも1つ探しておく（選ばなかったときのため）
    private func destinationChanged(_ value: String) {
        // 候補から選んで入った名前なら、何もしない（選んだ場所を自動の検索で上書きしない）
        if let pickedDestination, pickedDestination == value { return }
        pickedDestination = nil
        destinationSuggestions.update(value)
        searchLocationCoordinate(for: value)
    }

    /// 候補を選んだ。その場所の座標と名前を行き先にする
    private func pickDestination(_ completion: MKLocalSearchCompletion) {
        destinationSuggestions.didPick(completion)
        destinationSearchTask?.cancel()
        // 先に覚えておく（保存を押されたら、この結果を待つ。`settleDestinationCoordinate`）
        pickedDestination = completion.title
        destinationSearchTask = Task { @MainActor in
            guard let found = await DestinationGeocoder.match(for: completion), !Task.isCancelled else {
                destinationSearchTask = nil
                return
            }
            destination = completion.title
            destinationCoordinate = (found.coordinate.latitude, found.coordinate.longitude)
            destinationLabel = completion.subtitle.isEmpty ? completion.title : "\(completion.title)（\(completion.subtitle)）"
            destinationSearchTask = nil
        }
    }

    private func searchLocationCoordinate(for query: String) {
        // 打っている途中の検索は捨てる。残すと古い結果が後から上書きする
        destinationSearchTask?.cancel()

        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            destinationCoordinate = nil
            return
        }

        destinationSearchTask = Task { @MainActor in
            let found = await DestinationGeocoder.match(for: query)
            guard !Task.isCancelled else { return }
            destinationCoordinate = found.map { ($0.coordinate.latitude, $0.coordinate.longitude) }
            destinationLabel = found?.label
            // 終わったことを保存側に伝える（検索中なら保存が待つ）
            destinationSearchTask = nil
        }
    }

    /// 保存の前に、目的地の座標がそろうのを待つ。
    ///
    /// 検索は入力が止まって0.5秒後に始まり、通信を経て座標が入る。
    /// 以前は保存がこれを待たず、「沖縄」と打ってすぐ保存すると座標が空のまま残り、
    /// 天気が「設定された場所には天気の情報がありませんでした」になっていた。
    /// 検索中か、座標がまだ無いときは、ここで引き直してから保存する
    private func settleDestinationCoordinate() async {
        let query = destination.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, destinationCoordinate == nil || destinationSearchTask != nil else { return }

        // 候補を選んでいる途中なら、その結果を待つ（自動の検索で上書きしない）
        if pickedDestination == nil {
            destinationSearchTask?.cancel()
            destinationSearchTask = nil
        }
        if let running = destinationSearchTask {
            await running.value
            if destinationCoordinate != nil { return }
        }
        let found = await DestinationGeocoder.match(for: query, debounce: 0)
        destinationCoordinate = found.map { ($0.coordinate.latitude, $0.coordinate.longitude) }
        destinationLabel = found?.label
    }

}
