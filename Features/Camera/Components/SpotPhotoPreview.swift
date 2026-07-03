import SwiftUI

struct SpotPhotoPreview: View {
    let image: UIImage

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFill()
            .frame(height: 260)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppColor.border, lineWidth: 1))
            .clipped()
    }
}

#Preview {
    SpotPhotoPreview(image: UIImage(systemName: "car.side.fill") ?? UIImage())
        .padding(16)
        .background(AppColor.background)
}
