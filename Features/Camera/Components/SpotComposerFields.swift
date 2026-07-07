import SwiftUI
import UIKit

struct SpotComposerFields: View {
    @Binding var year: String
    @Binding var make: String
    @Binding var model: String
    @Binding var color: String
    @Binding var trim: String
    @Binding var caption: String
    @Binding var locationLabel: String
    let makeOptions: [String]
    let colorOptions: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            fieldGroup {
                labeledField("Year", text: $year, placeholder: "e.g. 2021", keyboard: .numberPad)
                Divider().background(AppColor.border)
                SearchableSelectField(label: "Make", placeholder: "Select make", selection: $make, options: makeOptions)
                Divider().background(AppColor.border)
                labeledField("Model", text: $model, placeholder: "e.g. WRX")
                Divider().background(AppColor.border)
                labeledField("Trim", text: $trim, placeholder: "e.g. Premium")
                Divider().background(AppColor.border)
                SearchableSelectField(label: "Color", placeholder: "Select color", selection: $color, options: colorOptions)
            }

            fieldGroup {
                labeledField("Location", text: $locationLabel, placeholder: "City, ST")
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Caption (optional)")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(AppColor.textFaint)
                    .textCase(.uppercase)
                    .kerning(0.4)
                TextField("What made this one worth spotting?", text: $caption, axis: .vertical)
                    .lineLimit(2...4)
                    .foregroundColor(AppColor.textMain)
                    .padding(10)
                    .background(AppColor.raised)
                    .cornerRadius(10)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(AppColor.border, lineWidth: 1))
            }
        }
    }

    @ViewBuilder
    private func fieldGroup<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
            .background(AppColor.raised)
            .cornerRadius(10)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(AppColor.border, lineWidth: 1))
    }

    private func labeledField(
        _ label: String, text: Binding<String>, placeholder: String, keyboard: UIKeyboardType = .default
    ) -> some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .foregroundColor(AppColor.textFaint)
                .frame(width: 70, alignment: .leading)
            TextField(placeholder, text: text)
                .keyboardType(keyboard)
                .foregroundColor(AppColor.textMain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}

#Preview {
    SpotComposerFields(
        year: .constant("2020"), make: .constant("Subaru"), model: .constant("WRX"),
        color: .constant("WR Blue"), trim: .constant("Premium"),
        caption: .constant(""), locationLabel: .constant("Philadelphia, PA"),
        makeOptions: CarCatalog.mergedMakes(catalogMakes: []), colorOptions: CarCatalog.colors
    )
    .padding(16)
    .background(AppColor.background)
}
