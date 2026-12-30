//
//  CandidateList.swift
//  The Chinese words to pick from: one scrolling line above the keys, and a
//  grid over the keys when it is expanded.
//

import UIKit

final class CandidateList: UICollectionView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    var items: [String] = [] {
        didSet {
            guard items != oldValue else { return }
            reloadData()
            setContentOffset(.zero, animated: false)
        }
    }
    var onPick: ((Int) -> Void)?

    private let horizontal: Bool
    private var laidOutSize = CGSize.zero
    private static let font = UIFont.systemFont(ofSize: 20)

    init(horizontal: Bool) {
        self.horizontal = horizontal
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = horizontal ? .horizontal : .vertical
        layout.minimumInteritemSpacing = 0
        layout.minimumLineSpacing = 0
        super.init(frame: .zero, collectionViewLayout: layout)
        backgroundColor = .clear
        showsHorizontalScrollIndicator = false
        register(CandidateCell.self, forCellWithReuseIdentifier: "candidate")
        dataSource = self
        delegate = self
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    override func layoutSubviews() {
        if bounds.size != laidOutSize {         // item sizes depend on the list's size
            laidOutSize = bounds.size
            collectionViewLayout.invalidateLayout()
        }
        super.layoutSubviews()
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        items.count
    }

    func collectionView(_ collectionView: UICollectionView,
                        cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "candidate", for: indexPath)
        if let cell = cell as? CandidateCell {
            // The first one is what the space bar types.
            cell.label.text = items[indexPath.item]
            cell.label.font = indexPath.item == 0 ? .systemFont(ofSize: 20, weight: .semibold) : Self.font
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        let text = items[indexPath.item] as NSString
        let width = max(44, ceil(text.size(withAttributes: [.font: Self.font]).width) + 22)
        return CGSize(width: max(1, min(width, bounds.width)),
                      height: horizontal ? max(1, bounds.height) : 44)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        onPick?(indexPath.item)
    }
}

private final class CandidateCell: UICollectionViewCell {
    let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.textAlignment = .center
        label.textColor = .label
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.6
        label.frame = contentView.bounds.insetBy(dx: 6, dy: 0)
        label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.addSubview(label)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    override var accessibilityLabel: String? {
        get { label.text }
        set { }
    }

    override var isHighlighted: Bool {
        didSet { contentView.backgroundColor = isHighlighted ? .tertiarySystemFill : .clear }
    }
}
