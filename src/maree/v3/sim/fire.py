"""sim.fire — propagation déterministe de fumée/feu sur grille grossière.

Modèle cellulaire **par étage**, paramétrable et déterministe :

* grille ~1 m par étage (cellule paramétrable), initialisée paresseusement ;
* diffusion locale (4-voisins) dans un même espace ;
* advection simple (vent paramétrable, nul par défaut) ;
* puits / décroissance par tick quand la source tarit ;
* émission modulée par la courbe ``hrr_kw`` (puissance vs temps simulé) quand
  fournie, sinon intensité décroissante simple ;
* passage entre espaces **uniquement par les ``portals`` ouverts** (cloisons et
  murs bloquent) ;
* passage vertical par les ``vertical`` (escaliers/escalators), fraction du flux
  à taux réduit ;
* obstacles exclus du champ (walkable) ;
* nombre de cellules actives borné, grille numpy + masques précalculés.

Aucun ``hash()``, aucun aléa non seedé : même configuration ⇒ mêmes cellules.

Le module ne connaît pas les agents : il expose un champ de densité par étage
et des "hotspots" (foyers dérivés des cellules denses) que l'orchestrateur
synchronise dans ``Scene.hazards`` pour la perception existante.
"""

from __future__ import annotations

import math
from dataclasses import dataclass
from typing import Any

import numpy as np
from shapely.geometry import LineString, Polygon
from shapely.geometry import Point as ShapelyPoint

from maree.v3.world.navgraph import NavigationGraph
from maree.v3.world.worldspec import (
    Level,
    Point,
    WorldSpec,
)

#: identifiant préfixe des hotspots injectés dans ``Scene.hazards``.
HOTSPOT_ID_PREFIX = "fh_"

#: densité en dessous de laquelle une cellule est considérée inactive.
MIN_DENSITY = 1e-4

#: densité de référence pour mapper l'intensité d'un hotspot (0..1+).
HOTSPOT_DENSITY_SCALE = 0.1

#: intensité minimale / maximale d'un hotspot.
HOTSPOT_INTENSITY_MIN = 0.2
HOTSPOT_INTENSITY_MAX = 1.5

#: rayon min / max (m) d'un hotspot.
HOTSPOT_RADIUS_MIN = 2.0
HOTSPOT_RADIUS_MAX = 30.0

#: facteur de conversion kW -> unité de densité injectée par tick.
KW_TO_DENSITY = 1e-4

#: nombre maximal de cellules actives suivies par étage (borne le coût).
MAX_ACTIVE_CELLS = 20_000

#: nombre maximal de cellules publiées dans une trame (rendu).
MAX_PUBLISHED_CELLS = 200

#: seuil pour considérer une cellule comme "significative" (rendu / hotspot).
SIGNIFICANT_DENSITY = 0.02

#: fraction du flux transmise d'un étage à l'autre par un lien vertical.
VERTICAL_FRACTION = 0.30

#: perte supplémentaire (0..1) à chaque traversée de lien vertical.
VERTICAL_DECAY = 0.5


@dataclass(frozen=True, slots=True)
class FireConfig:
    """Configuration du modèle de propagation."""

    cell_size: float = 1.0          # m, taille d'une cellule
    diffusion: float = 0.35         # fraction de densité diffusée par tick
    decay: float = 0.08             # fraction perdue par tick (puits)
    advection: tuple[float, float] = (0.0, 0.0)  # vent (m/tick), (0,0) = nul
    vertical_fraction: float = VERTICAL_FRACTION
    vertical_decay: float = VERTICAL_DECAY
    emission_scale: float = KW_TO_DENSITY
    seconds_per_tick: float = 0.6
    min_density: float = MIN_DENSITY
    max_active_cells: int = MAX_ACTIVE_CELLS
    max_published_cells: int = MAX_PUBLISHED_CELLS
    significant_density: float = SIGNIFICANT_DENSITY


@dataclass(frozen=True, slots=True)
class FireSource:
    """Source de feu initiale (issue de ``world.hazards``)."""

    id: str
    level: str
    point: Point                      # position monde (m)
    hrr_kw: tuple[Point, ...] = ()    # (t_seconds, kW) points de la courbe
    soot_yield: float = 0.07
    start_tick: int = 0               # tick à partir duquel la source émet


@dataclass(frozen=True, slots=True)
class Hotspot:
    """Foyer dérivé d'une cellule dense, pour injection dans Scene.hazards."""

    id: str
    level: str
    origin: Point
    radius: float
    intensity: float
    density: float


class _LevelGrid:
    """Grille et masques précalculés pour un étage."""

    __slots__ = (
        "can_send_e",
        "can_send_n",
        "can_send_s",
        "can_send_w",
        "cell_center",   # (ny, nx, 2) monde (x, y) du centre de chaque cellule
        "cell_size",
        "density",
        "level_id",
        "minx",
        "miny",
        "num_crossable",
        "nx",
        "ny",
        "space",
        "vertical_to",   # level_id -> dict flat_idx -> flat_idx (dest level)
        "walkable",
    )

    def __init__(self) -> None:
        self.level_id = ""
        self.cell_size = 1.0
        self.minx = 0.0
        self.miny = 0.0
        self.nx = 0
        self.ny = 0
        self.density = np.zeros((0, 0), dtype=np.float64)
        self.walkable = np.zeros((0, 0), dtype=bool)
        self.space: np.ndarray = np.zeros((0, 0), dtype=object)
        self.can_send_e = np.zeros((0, 0), dtype=bool)
        self.can_send_w = np.zeros((0, 0), dtype=bool)
        self.can_send_n = np.zeros((0, 0), dtype=bool)
        self.can_send_s = np.zeros((0, 0), dtype=bool)
        self.num_crossable = np.zeros((0, 0), dtype=np.float64)
        self.vertical_to: dict[str, dict[int, int]] = {}
        self.cell_center = np.zeros((0, 0, 2), dtype=np.float64)

    def world_of(self, flat: int) -> Point:
        iy, ix = divmod(flat, self.nx)
        return (
            self.minx + (ix + 0.5) * self.cell_size,
            self.miny + (iy + 0.5) * self.cell_size,
        )


def _polygon(ring: Any) -> Polygon:
    return Polygon([(float(p[0]), float(p[1])) for p in ring])


def _interp_hrr(hrr_kw: tuple[Point, ...], sim_time: float) -> float:
    """Puissance (kW) à l'instant simulé par interpolation linéaire par morceaux."""
    if not hrr_kw:
        return 0.0
    times = np.array([p[0] for p in hrr_kw], dtype=np.float64)
    powers = np.array([p[1] for p in hrr_kw], dtype=np.float64)
    return float(np.interp(sim_time, times, powers))


class FireField:
    """Champ de fumée/feu par étage, évolution déterministe tick par tick."""

    def __init__(
        self,
        world: WorldSpec,
        config: FireConfig | None = None,
        navgraph: NavigationGraph | None = None,
    ) -> None:
        self.config = config or FireConfig()
        self.navgraph = navgraph or NavigationGraph(world)
        self._levels: dict[str, _LevelGrid] = {}
        self._sources: dict[str, list[FireSource]] = {}  # level_id -> sources
        self.tick = -1
        self._built = False
        self._build(world)

    # --- construction (paresseuse : grilles bâties à la première utilisation) ---
    def _build(self, world: WorldSpec) -> None:
        for lv in world.levels:
            grid = self._build_level(lv, world)
            self._levels[lv.id] = grid
            self._sources[lv.id] = []
        # sources déclarées dans le monde (définit les foyers initiaux)
        for h in world.hazards:
            if h.level in self._levels:
                self._sources[h.level].append(
                    FireSource(
                        id=h.id,
                        level=h.level,
                        point=h.position,
                        hrr_kw=h.hrr_kw,
                        soot_yield=h.soot_yield,
                        start_tick=0,
                    )
                )
        self._wire_vertical(world)
        self._built = True

    def _build_level(self, lv: Level, world: WorldSpec) -> _LevelGrid:
        cfg = self.config
        cs = cfg.cell_size
        outline = _polygon(lv.outline)
        walkable = outline
        for hole in lv.holes:
            walkable = walkable.difference(_polygon(hole))
        for ob in lv.obstacles:
            walkable = walkable.difference(_polygon(ob.polygon))
        if walkable.is_empty:
            walkable = outline  # repli défensif (ne devrait pas arriver)

        minx, miny, maxx, maxy = outline.bounds
        nx = max(1, math.ceil((maxx - minx) / cs))
        ny = max(1, math.ceil((maxy - miny) / cs))

        # centres des cellules
        xs = minx + (np.arange(nx) + 0.5) * cs
        ys = miny + (np.arange(ny) + 0.5) * cs
        xx, yy = np.meshgrid(xs, ys)  # (ny, nx)
        centers = np.stack([xx, yy], axis=-1)

        walkable_mask = np.zeros((ny, nx), dtype=bool)
        space = np.empty((ny, nx), dtype=object)
        for iy in range(ny):
            for ix in range(nx):
                pt = ShapelyPoint(float(centers[iy, ix, 0]), float(centers[iy, ix, 1]))
                if walkable.covers(pt):
                    walkable_mask[iy, ix] = True
                    space[iy, ix] = self.navgraph.space_at(
                        (float(pt.x), float(pt.y)), lv.id
                    )

        grid = _LevelGrid()
        grid.level_id = lv.id
        grid.cell_size = cs
        grid.minx = float(minx)
        grid.miny = float(miny)
        grid.nx = nx
        grid.ny = ny
        grid.density = np.zeros((ny, nx), dtype=np.float64)
        grid.walkable = walkable_mask
        grid.space = space
        grid.cell_center = centers
        self._compute_links(grid, lv)
        return grid

    def _compute_links(self, grid: _LevelGrid, lv: Level) -> None:
        """Masques de diffusion 4-voisins et passages par portails ouverts.

        Deux cellules voisines partagent un flux si elles sont dans le même
        espace, OU si l'arête partagée est traversée par un portail ouvert
        reliant leurs deux espaces. Une cloison sans portail ⇒ pas de flux.
        """
        ny, nx = grid.ny, grid.nx
        walkable = grid.walkable
        space = grid.space

        can_send_e = np.zeros((ny, nx), dtype=bool)
        can_send_w = np.zeros((ny, nx), dtype=bool)
        can_send_n = np.zeros((ny, nx), dtype=bool)
        can_send_s = np.zeros((ny, nx), dtype=bool)

        # portails ouverts par niveau, indexés par paire d'espaces non ordonnée
        open_portals: list[tuple[frozenset[str], LineString]] = []
        for p in lv.portals:
            if str(p.state) != "open":
                continue
            seg = LineString(
                [
                    (float(p.segment[0][0]), float(p.segment[0][1])),
                    (float(p.segment[1][0]), float(p.segment[1][1])),
                ]
            )
            open_portals.append((frozenset(p.between), seg))

        def edge_crosses_portal(edge: LineString, sp_a: str, sp_b: str) -> bool:
            pair = frozenset({sp_a, sp_b})
            return any(spaces == pair and edge.intersects(seg) for spaces, seg in open_portals)

        cs = grid.cell_size
        for iy in range(ny):
            for ix in range(nx):
                if not walkable[iy, ix]:
                    continue
                sp = space[iy, ix]
                if sp is None:
                    continue
                # Est
                if ix + 1 < nx and walkable[iy, ix + 1]:
                    nsp = space[iy, ix + 1]
                    if nsp == sp:
                        can_send_e[iy, ix] = True
                    elif nsp is not None:
                        edge = LineString(
                            [
                                (grid.minx + (ix + 1) * cs, grid.miny + iy * cs),
                                (grid.minx + (ix + 1) * cs, grid.miny + (iy + 1) * cs),
                            ]
                        )
                        if edge_crosses_portal(edge, sp, nsp):
                            can_send_e[iy, ix] = True
                # Ouest
                if ix - 1 >= 0 and walkable[iy, ix - 1]:
                    nsp = space[iy, ix - 1]
                    if nsp == sp:
                        can_send_w[iy, ix] = True
                    elif nsp is not None:
                        edge = LineString(
                            [
                                (grid.minx + ix * cs, grid.miny + iy * cs),
                                (grid.minx + ix * cs, grid.miny + (iy + 1) * cs),
                            ]
                        )
                        if edge_crosses_portal(edge, sp, nsp):
                            can_send_w[iy, ix] = True
                # Nord (iy - 1)
                if iy - 1 >= 0 and walkable[iy - 1, ix]:
                    nsp = space[iy - 1, ix]
                    if nsp == sp:
                        can_send_n[iy, ix] = True
                    elif nsp is not None:
                        edge = LineString(
                            [
                                (grid.minx + ix * cs, grid.miny + iy * cs),
                                (grid.minx + (ix + 1) * cs, grid.miny + iy * cs),
                            ]
                        )
                        if edge_crosses_portal(edge, sp, nsp):
                            can_send_n[iy, ix] = True
                # Sud (iy + 1)
                if iy + 1 < ny and walkable[iy + 1, ix]:
                    nsp = space[iy + 1, ix]
                    if nsp == sp:
                        can_send_s[iy, ix] = True
                    elif nsp is not None:
                        edge = LineString(
                            [
                                (grid.minx + ix * cs, grid.miny + (iy + 1) * cs),
                                (grid.minx + (ix + 1) * cs, grid.miny + (iy + 1) * cs),
                            ]
                        )
                        if edge_crosses_portal(edge, sp, nsp):
                            can_send_s[iy, ix] = True

        grid.can_send_e = can_send_e
        grid.can_send_w = can_send_w
        grid.can_send_n = can_send_n
        grid.can_send_s = can_send_s
        num = (
            can_send_e.astype(np.float64)
            + can_send_w.astype(np.float64)
            + can_send_n.astype(np.float64)
            + can_send_s.astype(np.float64)
        )
        grid.num_crossable = num

    def _wire_vertical(self, world: WorldSpec) -> None:
        """Lie les cellules de cage d'escalier entre deux étages (même x,y)."""
        for v in world.vertical:
            if v.from_level not in self._levels or v.to_level not in self._levels:
                continue
            g_from = self._levels[v.from_level]
            g_to = self._levels[v.to_level]
            shaft = _polygon(v.polygon)
            mapping: dict[int, int] = {}
            for flat in range(g_from.nx * g_from.ny):
                iy, ix = divmod(flat, g_from.nx)
                if not g_from.walkable[iy, ix]:
                    continue
                wx, wy = g_from.world_of(flat)
                if not shaft.covers(ShapelyPoint(wx, wy)):
                    continue
                # cellule correspondante à l'étage destination (même monde x,y)
                ix2 = int((wx - g_to.minx) / g_to.cell_size)
                iy2 = int((wy - g_to.miny) / g_to.cell_size)
                if 0 <= ix2 < g_to.nx and 0 <= iy2 < g_to.ny and g_to.walkable[iy2, ix2]:
                    mapping[flat] = iy2 * g_to.nx + ix2
            if mapping:
                g_from.vertical_to.setdefault(v.to_level, {}).update(mapping)
                g_to.vertical_to.setdefault(v.from_level, {}).update(
                    {dst: src for src, dst in mapping.items()}
                )

    # --- API ---
    def level_ids(self) -> list[str]:
        return list(self._levels.keys())

    def grid(self, level_id: str) -> _LevelGrid | None:
        return self._levels.get(level_id)

    def add_source(self, source: FireSource) -> None:
        self._sources.setdefault(source.level, []).append(source)

    def _cell_of(self, grid: _LevelGrid, point: Point) -> int | None:
        wx, wy = point
        ix = int((wx - grid.minx) / grid.cell_size)
        iy = int((wy - grid.miny) / grid.cell_size)
        if 0 <= ix < grid.nx and 0 <= iy < grid.ny and grid.walkable[iy, ix]:
            return iy * grid.nx + ix
        return None

    def advance(self, tick: int) -> list[Hotspot]:
        """Fait évoluer le champ d'un tick et retourne les hotspots significatifs.

        ``tick`` sert aussi d'horloge simulée (``sim_time = tick * seconds_per_tick``)
        pour évaluer la courbe ``hrr_kw``.
        """
        self.tick = tick
        cfg = self.config
        sim_time = tick * cfg.seconds_per_tick

        for grid in self._levels.values():
            if not grid.walkable.any():
                continue
            density = grid.density

            # 1) émission des sources actives sur ce niveau
            for src in self._sources.get(grid.level_id, []):
                if tick < src.start_tick:
                    continue
                if src.hrr_kw:
                    power = _interp_hrr(src.hrr_kw, sim_time)
                else:
                    # source sans courbe : intensité décroissante simple
                    age = tick - src.start_tick
                    power = max(0.0, 1.0 - 0.1 * age)
                emission = power * src.soot_yield * cfg.emission_scale
                if emission > 0.0:
                    flat = self._cell_of(grid, src.point)
                    if flat is not None:
                        iy, ix = divmod(flat, grid.nx)
                        density[iy, ix] += emission

            # 2) puits / décroissance
            density *= 1.0 - cfg.decay

            # 3) diffusion vectorisée (4-voisins, même espace ou portail ouvert)
            received = np.zeros_like(density)
            keep = 1.0 - cfg.diffusion - cfg.decay
            nbr = grid.num_crossable
            safe_nbr = np.where(nbr > 0.0, nbr, 1.0)

            send_e = density * cfg.diffusion * grid.can_send_e / safe_nbr
            send_w = density * cfg.diffusion * grid.can_send_w / safe_nbr
            send_n = density * cfg.diffusion * grid.can_send_n / safe_nbr
            send_s = density * cfg.diffusion * grid.can_send_s / safe_nbr

            # flux reçus : chaque cellule reçoit de ses voisins émetteurs
            received[:, 1:] += send_e[:, :-1]   # est de (iy, ix-1) -> (iy, ix)
            received[:, :-1] += send_w[:, 1:]   # ouest de (iy, ix+1) -> (iy, ix)
            received[1:, :] += send_n[:-1, :]   # nord de (iy-1, ix) -> (iy, ix)
            received[:-1, :] += send_s[1:, :]   # sud de (iy+1, ix) -> (iy, ix)

            next_density = density * keep + received
            # cellules non marchables ⇒ toujours vide
            next_density[~grid.walkable] = 0.0
            next_density = np.maximum(next_density, 0.0)
            grid.density = next_density

            # 4) passage vertical (escaliers / escalators) : taux réduit
            if grid.vertical_to:
                self._advance_vertical(grid)

            # 5) advection simple (vent), nul par défaut
            if cfg.advection != (0.0, 0.0):
                self._advect(grid)

            # 6) bornage des cellules actives
            self._prune(grid)

        return self.hotspots()

    def _advance_vertical(self, grid: _LevelGrid) -> None:
        """Transfère une fraction du flux vers l'étage relié (zone du lien)."""
        cfg = self.config
        for to_level, mapping in grid.vertical_to.items():
            dest = self._levels.get(to_level)
            if dest is None:
                continue
            transfers: list[tuple[int, float]] = []
            for flat_src, flat_dst in mapping.items():
                iy, ix = divmod(flat_src, grid.nx)
                dens = float(grid.density[iy, ix])
                if dens <= cfg.min_density:
                    continue
                amount = dens * cfg.vertical_fraction * cfg.vertical_decay
                if amount > 0.0:
                    transfers.append((flat_dst, amount))
                    grid.density[iy, ix] = dens * (
                        1.0 - cfg.vertical_fraction * cfg.vertical_decay
                    )
            for flat_dst, amount in transfers:
                iy, ix = divmod(flat_dst, dest.nx)
                dest.density[iy, ix] += amount

    def _advect(self, grid: _LevelGrid) -> None:
        """Advection simple : décale le champ dans la direction du vent."""
        vx, vy = self.config.advection
        cs = grid.cell_size
        shift_x = round(vx / cs)
        shift_y = round(vy / cs)
        if shift_x == 0 and shift_y == 0:
            return
        moved = np.roll(grid.density, shift=shift_y, axis=0)
        moved = np.roll(moved, shift=shift_x, axis=1)
        moved[~grid.walkable] = 0.0
        # les bords se vident (pas de rentrée par l'extérieur)
        if shift_y > 0:
            moved[:shift_y, :] = 0.0
        elif shift_y < 0:
            moved[shift_y:, :] = 0.0
        if shift_x > 0:
            moved[:, :shift_x] = 0.0
        elif shift_x < 0:
            moved[:, shift_x:] = 0.0
        grid.density = moved

    def _prune(self, grid: _LevelGrid) -> None:
        cfg = self.config
        grid.density[grid.density < cfg.min_density] = 0.0

    def hotspots(self) -> list[Hotspot]:
        """Cellules significatives transformées en hotspots (ids stables)."""
        cfg = self.config
        hotspots: list[Hotspot] = []
        for level_id, grid in self._levels.items():
            density = grid.density
            if not density.any():
                continue
            idx = np.argwhere(density > cfg.significant_density)
            if idx.size == 0:
                continue
            cells = [
                (float(density[iy, ix]), int(iy), int(ix)) for iy, ix in idx
            ]
            cells.sort(key=lambda c: -c[0])
            for density_val, iy, ix in cells[: cfg.max_published_cells]:
                wx, wy = grid.world_of(iy * grid.nx + ix)
                intensity = min(
                    HOTSPOT_INTENSITY_MAX,
                    max(HOTSPOT_INTENSITY_MIN, density_val / HOTSPOT_DENSITY_SCALE),
                )
                radius = min(
                    HOTSPOT_RADIUS_MAX,
                    max(HOTSPOT_RADIUS_MIN, 4.0 + 6.0 * intensity),
                )
                hid = f"{HOTSPOT_ID_PREFIX}{level_id}_{ix}_{iy}"
                hotspots.append(
                    Hotspot(
                        id=hid,
                        level=level_id,
                        origin=(round(wx, 3), round(wy, 3)),
                        radius=round(radius, 2),
                        intensity=round(intensity, 3),
                        density=round(float(density_val), 4),
                    )
                )
        hotspots.sort(key=lambda h: -h.density)
        return hotspots[: cfg.max_published_cells]

    def active_cells(self) -> list[tuple[str, int, int, float]]:
        """Liste brute (level, iy, ix, density) des cellules actives."""
        cfg = self.config
        out: list[tuple[str, int, int, float]] = []
        for level_id, grid in self._levels.items():
            density = grid.density
            if not density.any():
                continue
            for iy, ix in np.argwhere(density > cfg.min_density):
                out.append((level_id, int(iy), int(ix), float(density[iy, ix])))
        return out

    def publish_cells(self) -> list[dict[str, object]]:
        """Cellules actives significatives pour le trame WS ``cells`` (plafonné)."""
        cells: list[dict[str, object]] = []
        for level_id, grid in self._levels.items():
            density = grid.density
            if not density.any():
                continue
            for iy, ix in np.argwhere(density > self.config.significant_density):
                wx, wy = grid.world_of(iy * grid.nx + ix)
                cells.append(
                    {
                        "level": level_id,
                        "x": round(float(wx), 2),
                        "y": round(float(wy), 2),
                        "density": round(float(density[iy, ix]), 4),
                    }
                )
        cells.sort(key=lambda c: float(c["density"]), reverse=True)  # type: ignore[arg-type]
        return cells[: self.config.max_published_cells]

    def has_activity(self) -> bool:
        for grid in self._levels.values():
            if grid.density.size and grid.density.max() > self.config.min_density:
                return True
        return False


def fire_field_from_world(
    world: WorldSpec,
    navgraph: NavigationGraph | None = None,
    config: FireConfig | None = None,
) -> FireField:
    """Construit un champ depuis un WorldSpec (grilles préparées, sources chargées)."""
    return FireField(world=world, config=config, navgraph=navgraph)


__all__ = [
    "HOTSPOT_ID_PREFIX",
    "FireConfig",
    "FireField",
    "FireSource",
    "Hotspot",
    "fire_field_from_world",
]
