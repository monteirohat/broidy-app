import Observation

/// The designs there are, and the one that's open.
///
/// They're kept from one opening of the app to the next: each is written
/// to the store as it's made and as it's changed, and they're all read
/// from it to begin with.
@Observable
final class Library {
    private(set) var designs: [DesignModel] = []
    /// Where they're kept. None: nowhere, and closing the app loses them
    /// (a preview's).
    @ObservationIgnored private let store: DesignStore?
    /// The design in the editor; none on the start screen.
    var open: DesignModel? {
        didSet {
            if let open {
                lastOpened = open.id
            }
        }
    }
    /// The design that was in the editor last.
    private(set) var lastOpened: DesignModel.ID?

    /// The designs, the one changed latest first.
    var recent: [DesignModel] {
        designs.sorted { $0.edited > $1.edited }
    }

    init(store: DesignStore? = DesignStore()) {
        self.store = store
        designs = store?.designs() ?? []
        for design in designs {
            watch(design)
        }
    }

    /// Has a design kept from now on: as it is, and again whenever it's
    /// changed.
    private func keep(_ design: DesignModel) {
        store?.keep(design)
        watch(design)
    }

    private func watch(_ design: DesignModel) {
        design.onEdit = { [weak self] design in self?.store?.changed(design) }
    }

    /// Has every change made so far kept, now: the app is being put away,
    /// and may be closed before it's seen again.
    func keepAll() {
        store?.keepAll()
    }

    /// Makes a design and opens it (or, made by an agent, leaves what's
    /// on the screen there).
    @discardableResult
    func create(name: String, hoop: Hoop, unit: LengthUnit, opening: Bool = true) -> DesignModel {
        let design = DesignModel(name: name, hoop: hoop, unit: unit)
        designs.insert(design, at: 0)
        if opening {
            open = design
        }
        keep(design)
        return design
    }

    /// Opens a design read from an SVG (Broidy's own, or any drawing), as
    /// a new one called `name`: on the hoop it says, or one it fits in.
    /// Nothing, where it isn't a drawing, or there's nothing to sew of it
    /// (and no picture to draw over, of one of Broidy's own).
    @discardableResult
    func open(svg: String, name: String, unit: LengthUnit) -> DesignModel? {
        guard let opened = Stitcher.opened(svg: svg) else { return nil }
        let design = DesignModel(name: name, hoop: Hoop.usual, unit: unit)
        guard design.load(opened) > 0 || !design.references.isEmpty else { return nil }
        if let said = opened.hoop, said.count == 2, Hoop(width: said[0], height: said[1]).isValid {
            design.setHoop(Hoop(width: said[0], height: said[1]))
        } else {
            design.setHoop(Hoop.fitting(design.sewnBounds.size))
        }
        designs.insert(design, at: 0)
        open = design
        keep(design)
        return design
    }

    /// Takes a design away, for good.
    func delete(_ design: DesignModel) {
        design.onEdit = nil
        store?.forget(design)
        designs.removeAll { $0.id == design.id }
        if open?.id == design.id {
            open = nil
        }
        if lastOpened == design.id {
            lastOpened = nil
        }
    }
}
