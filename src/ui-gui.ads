------------------------------------------------------------------------------
-- Graphical chess board built on raylib.
-- Ported from the Haskell reference UI (app/UI/Gui.hs, UI/Gui/Render.hs,
-- UI/Gui/BoardViewModel.hs), simplified for a first version:
--   - click-to-move input (no drag-and-drop, no move animation)
--   - synchronous engine search (UI pauses briefly during the engine turn)
--   - no opening book, no PGN/FEN loading from the GUI
------------------------------------------------------------------------------

package Ui.Gui
is

   -- Run the GUI main loop until the window is closed.
   --
   -- When Vs_Engine is False (the default) the game is human vs human.
   -- When Vs_Engine is True the engine plays Dark (Player_B) and searches
   -- at depth Engine_Depth; the human plays Light (Player_A).
   procedure Run_GUI
     (Vs_Engine    : Boolean := False;
      Engine_Depth : Positive := 3);

end Ui.Gui;
