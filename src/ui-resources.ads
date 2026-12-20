------------------------------------------------------------------------------
-- GUI resources: IO objects that only exist after the window (and its GL
-- context) has been created. Ported from the Haskell UI/Gui/Resources.hs.
--
-- Resources_Type is a limited controlled type: loading happens in
-- Initialize and unloading in Finalize, so the texture and font are
-- released automatically when the enclosing scope exits -- normally or
-- via an exception.
--
-- Declaration order matters: declare the window object FIRST so its
-- Initialize (InitWindow) runs before this Initialize (LoadTexture needs
-- a GL context), and this object finalizes before the window does (the
-- GL context must still be alive when the texture is unloaded).
------------------------------------------------------------------------------

with Ada.Finalization;
with Raylib;

package Ui.Resources
is

   type Resources_Type is limited new Ada.Finalization.Limited_Controlled
   with record
      Sheet   : Raylib.Texture;
      UI_Font : Raylib.Font;  -- all text: panel, menus, board coordinates
      Loaded  : Boolean := False;
   end record;

   overriding procedure Initialize (R : in out Resources_Type);
   overriding procedure Finalize (R : in out Resources_Type);

end Ui.Resources;
