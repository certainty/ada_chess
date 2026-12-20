------------------------------------------------------------------------------
-- Graphical chess board built on raylib.
-- Ported from the Haskell reference UI (app/UI/Gui.hs, UI/Gui/Render.hs,
-- UI/Gui/BoardViewModel.hs), simplified for a first version:
--   - click-to-move input (no drag-and-drop, no move animation)
--   - synchronous engine search (UI pauses briefly during the engine turn)
--   - no opening book, no PGN/FEN loading from the GUI
--
-- Concerns are separated into sibling packages under the Ui root,
-- mirroring the Haskell modules (a package spec cannot with its own
-- child in Ada, so these live under Ui rather than under Ui.Gui):
--   Ui.Config      -- pure configuration (UI/Gui/Config.hs)
--   Ui.Resources   -- texture/font, auto-loaded and unloaded
--                     (UI/Gui/Resources.hs)
--   Ui.Board_View  -- view-side board model: piece array + UI state,
--                     decoupled from engine internals
--                     (UI/Gui/BoardViewModel.hs)
--   Ui.Gui (this unit) -- window lifecycle, game state, main loop, and
--                     the engine-to-view translation (Sync_View)
------------------------------------------------------------------------------

with Ui.Config;

package Ui.Gui
is

   -- Run the GUI main loop until the window is closed.
   --
   -- Initial_Cfg describes the layout, theme and initial game mode; see
   -- Ui.Config for the defaults (human vs human) and Engine_Config (an
   -- engine opponent playing the opposite of Human_Color). The GUI keeps
   -- a mutable copy: the New Game dialog picks the opponent and side,
   -- and the settings dialog changes the engine mode, strength level
   -- and opening book at runtime.
   procedure Run_GUI
     (Initial_Cfg : Ui.Config.Config_Type := Ui.Config.Default_Config);

end Ui.Gui;
