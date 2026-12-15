part of '../../home_screen.dart';

extension _HomeBottomNavigation on _HomeScreenState {
  Widget _buildBottomNavigation() => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Builder(builder: (context) => MediaQuery.removePadding(
            context: context, removeBottom: true,
            child: const _ActiveOrderTrackingBar(),
          )),
          Builder(
            builder: (navContext) => SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(14, 5, 14, 10),
              child: Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: const Color(0xFF092E34),
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF092E34).withValues(alpha: 0.22),
                      blurRadius: 18,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Material(
                  color: Colors.transparent,
                  child: Row(
                    children: List.generate(4, (index) {
                      const labels = ['Home', 'Services', 'Profile', 'More'];
                      const icons = [Icons.home_rounded, Icons.grid_view_rounded,
                        Icons.person_outline_rounded, Icons.menu_rounded];
                      final selected = index == 0;
                      final foreground = selected
                          ? const Color(0xFFFFCF40) : Colors.white;
                      return Expanded(
                        child: Semantics(
                          button: true,
                          selected: selected,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(17),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              switch (index) {
                                case 0:
                                  if (_homeScrollController.hasClients) {
                                    _homeScrollController.animateTo(0,
                                      duration: const Duration(milliseconds: 350),
                                      curve: Curves.easeOutCubic);
                                  }
                                  break;
                                case 1:
                                  _handleServiceTap('other_services', 'Other Services',
                                    const OtherServicesScreen(), requiresAuth: false);
                                  break;
                                case 2:
                                  if (!requireLoginGlobal('Please login to access profile')) return;
                                  GlobalLoader.run(
                                    duration: const Duration(milliseconds: 1800),
                                    task: () async {
                                      if (mounted) {
                                        Navigator.push(context, MaterialPageRoute(
                                          builder: (_) => const ProfileScreen2()));
                                      }
                                    },
                                  );
                                  break;
                                case 3:
                                  Scaffold.of(navContext).openDrawer();
                                  break;
                              }
                            },
                            child: Ink(
                              decoration: BoxDecoration(
                                color: selected ? const Color(0xFF14565C) : Colors.transparent,
                                borderRadius: BorderRadius.circular(17),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(icons[index], size: 25, color: foreground),
                                    const SizedBox(height: 5),
                                    Text(labels[index], maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: selected ? foreground : const Color(0xFFD0E2E3),
                                        fontSize: 11,
                                        fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ),
              ),
            ),
          ),
        ],
      );

}
